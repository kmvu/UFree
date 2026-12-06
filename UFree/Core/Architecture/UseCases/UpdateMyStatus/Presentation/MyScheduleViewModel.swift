//
//  MyScheduleViewModel.swift
//  UFree
//
//  Created by Khang Vu on 22/12/25.
//

import Foundation
import Combine

@MainActor
public final class MyScheduleViewModel: ObservableObject {
    @Published public var weeklySchedule: [DayAvailability] = []
    @Published public var selectedDate: Date = Date()
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String?
    
    private let updateUseCase: UpdateMyStatusUseCaseProtocol
    private let repository: AvailabilityRepository
    
    public init(updateUseCase: UpdateMyStatusUseCaseProtocol,
                repository: AvailabilityRepository) {
        self.updateUseCase = updateUseCase
        self.repository = repository
        
        setupInitialWeek()
    }

    /// Empty `nonisolated` deinit works around a Swift 6.2 / iOS 26.2 XCTest bug where
    /// MainActor-isolated class teardown aborts with "pointer being freed was not allocated".
    nonisolated deinit {}
    
    private func setupInitialWeek() {
        // Generate next 7 days starting from today with 'unknown' status
        let calendar = Calendar.current
        let today = Date()
        
        weeklySchedule = (0..<7).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: today) else {
                return nil
            }
            return DayAvailability(date: date, status: .unknown)
        }
    }
    
    public func loadSchedule() async {
        defer { isLoading = false }
        
        isLoading = true
        errorMessage = nil
        
        do {
            let userSchedule = try await repository.getMySchedule()
            
            // Merge loaded schedule with generated week
            // If a day exists in loaded schedule, use it; otherwise keep generated day
            let calendar = Calendar.current
            
            for (index, generatedDay) in weeklySchedule.enumerated() {
                if let loadedDay = userSchedule.weeklyStatus.first(where: { day in
                    calendar.isDate(day.date, inSameDayAs: generatedDay.date)
                }) {
                    weeklySchedule[index] = loadedDay
                }
            }
        } catch {
            // Quota Resilience: Handle Firestore Quota Exhaustion (code 8)
            let nsError = error as NSError
            if nsError.domain == "FirestoreErrorDomain" && nsError.code == 8 {
                errorMessage = "Quota exhausted. Please use 'The In-Person Handshake' (QR codes) for today."
            } else {
                errorMessage = "Failed to load schedule: \(error.localizedDescription)"
            }
        }
    }
    
    @discardableResult
    public func updateStatus(for day: DayAvailability) -> Task<Void, Never> {
        guard let index = weeklySchedule.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: day.date) }) else {
            return Task { }
        }
        
        let oldDay = weeklySchedule[index]
        weeklySchedule[index] = day
        ScheduleSnapshotStore.write(weeklySchedule)
        
        return Task {
            do {
                try await updateUseCase.execute(day: day)
                if day.isAvailable {
                    OnboardingProgressStore.shared.markFreeDay()
                }
            } catch {
                weeklySchedule[index] = oldDay
                errorMessage = "Failed to update status: \(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    public func toggleStatus(for day: DayAvailability) -> Task<Void, Never> {
        guard let index = weeklySchedule.firstIndex(where: { $0.id == day.id }) else {
            return Task { }
        }
        
        // Cycle to next status
        let nextStatus = cycleStatus(weeklySchedule[index].status)
        weeklySchedule[index].status = nextStatus
        
        // Update via use case
        let updatedDay = weeklySchedule[index]
        return Task {
            do {
                try await updateUseCase.execute(day: updatedDay)
                if updatedDay.isAvailable {
                    OnboardingProgressStore.shared.markFreeDay()
                }
            } catch {
                // Revert on error
                weeklySchedule[index].status = day.status
                errorMessage = "Failed to update status: \(error.localizedDescription)"
            }
        }
    }

    /// Marks the upcoming Saturday and Sunday as free (post-handshake CTA).
    public func markWeekendFree() async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today) // 1=Sun ... 7=Sat

        // Next Saturday and Sunday from today (including today if already weekend)
        var satOffset: Int
        var sunOffset: Int
        if weekday == 7 { // Saturday
            satOffset = 0
            sunOffset = 1
        } else if weekday == 1 { // Sunday
            satOffset = -1
            sunOffset = 0
        } else {
            satOffset = 7 - weekday
            sunOffset = satOffset + 1
        }

        for offset in [satOffset, sunOffset] where offset >= 0 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            var day = weeklySchedule.first(where: { calendar.isDate($0.date, inSameDayAs: date) })
                ?? DayAvailability(date: date, status: .free)
            day.status = .free
            await updateStatus(for: day).value
        }
        OnboardingProgressStore.shared.markFreeDay()
    }
    
    private func cycleStatus(_ current: AvailabilityStatus) -> AvailabilityStatus {
        switch current {
        case .busy: return .free
        case .free: return .morningOnly
        case .morningOnly: return .afternoonOnly
        case .afternoonOnly: return .eveningOnly
        case .eveningOnly: return .busy
        case .mixed: return .busy
        case .unknown: return .free  // First tap from unset marks free
        }
    }
}
