//
//  WatchExercisePickerView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

struct WatchExercisePickerView: View {
    @Environment(WatchStore.self) private var store
    @State private var selectedBodypart: String = "All"

    let onSelect: (WatchExerciseItem) -> Void

    private var bodyparts: [String] {
        let unique = Set(store.exercises.compactMap(\.bodypartName).filter { !$0.isEmpty })
        return ["All"] + unique.sorted()
    }

    private var filteredExercises: [WatchExerciseItem] {
        guard selectedBodypart != "All" else { return store.exercises }
        return store.exercises.filter { $0.bodypartName == selectedBodypart }
    }

    var body: some View {
        NavigationStack {
            List {
                if bodyparts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(bodyparts, id: \.self) { part in
                                let selected = part == selectedBodypart
                                Button {
                                    selectedBodypart = part
                                } label: {
                                    Text(part)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(selected ? store.onAccentColor : WatchDesign.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(selected ? store.accentColor : WatchDesign.surface)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                ForEach(filteredExercises) { exercise in
                    Button {
                        onSelect(exercise)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WatchDesign.textPrimary)
                                .lineLimit(1)

                            if let part = exercise.bodypartName, !part.isEmpty {
                                Text(part)
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchDesign.textSecondary)
                            }
                        }
                    }
                    .listRowBackground(WatchDesign.surface)
                }
            }
            .navigationTitle("Add Lift")
        }
    }
}
