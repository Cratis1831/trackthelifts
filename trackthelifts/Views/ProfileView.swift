//
//  ProfileView.swift
//  TrackTheLifts
//
//  Created by Ashkan Sotoudeh on 2025-07-02.
//

import SwiftUI

struct ProfileView: View {
    @Binding var isSettingsPresented: Bool

    init(isSettingsPresented: Binding<Bool> = .constant(false)) {
        _isSettingsPresented = isSettingsPresented
    }

    var body: some View {
        ProgressDashboardView(isSettingsPresented: $isSettingsPresented)
    }
}

#Preview {
    ProfileView()
        .modelContainer(for: [
            Workout.self, Exercise.self, Bodypart.self,
            ExerciseSet.self, WorkoutTemplate.self, WorkoutTemplateExercise.self,
        ])
}
