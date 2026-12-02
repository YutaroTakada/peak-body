import SwiftUI

/// 日詳細の「運動」から開く、選択日の運動一覧（SCR-10）。
/// 手入力の筋トレ（追加・スワイプ削除できる）と、ヘルスケアのワークアウト（読み取り表示のみ）を並べる。
struct WorkoutListView: View {
    @EnvironmentObject private var recordStore: RecordStore
    @EnvironmentObject private var healthKitService: HealthKitService
    @EnvironmentObject private var localization: AppLocalization
    @State private var showingForm = false

    let day: Date

    private var records: [WorkoutSession] {
        recordStore.workouts(on: day)
    }

    /// 連携済みで、この日の値を読み終えているときのヘルスケアの値
    private var health: HealthDailySummary? {
        guard
            let summary = healthKitService.summary,
            summary.isAuthorized,
            Calendar.autoupdatingCurrent.isDate(summary.date, inSameDayAs: day)
        else { return nil }
        return summary
    }

    var body: some View {
        List {
            Section(localization.text(.strengthTraining)) {
                strengthRows
            }

            if let health {
                Section {
                    if health.workouts.isEmpty {
                        Text(localization.text(.noHealthWorkouts))
                            .font(PeakTypography.supporting)
                            .foregroundStyle(PeakColor.textSecondary)
                    } else {
                        ForEach(health.workouts) { workout in
                            HStack(alignment: .firstTextBaseline, spacing: PeakSpacing.sm) {
                                VStack(alignment: .leading, spacing: PeakSpacing.xxxs) {
                                    Text("\(localization.text(workout.kind.localizationKey)) \(PBFormat.time.string(from: workout.startDate))")
                                        .font(PeakTypography.label)
                                    if let detail = workout.detailText(localization) {
                                        Text(detail)
                                            .font(PeakTypography.supporting)
                                            .foregroundStyle(PeakColor.textSecondary)
                                    }
                                }
                                Spacer(minLength: PeakSpacing.xs)
                                Text(workout.durationText(localization))
                                    .font(PeakTypography.body)
                                    .monospacedDigit()
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } header: {
                    Text(localization.text(.healthWorkouts))
                } footer: {
                    Text(localization.text(.healthEnergyNote))
                }
            }
        }
        .peakScrollableSurface()
        .navigationTitle(localization.text(.exerciseCategory))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingForm = true
                } label: {
                    Label(localization.text(.recordWorkout), systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingForm) {
            NavigationStack {
                WorkoutFormView(initialDate: recordEntryDate(on: day))
            }
        }
    }

    @ViewBuilder
    private var strengthRows: some View {
        if records.isEmpty {
            EmptyRecordView(text: localization.text(.workoutNotRecorded), systemImage: "figure.strengthtraining.traditional")
        } else {
            ForEach(records) { workout in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(PBFormat.dateTime(workout.performedAt, language: localization.language))
                            .font(.headline)
                        Spacer()
                        Text(localization.text(.setsSuffix, workout.totalSets))
                            .monospacedDigit()
                    }
                    Text(workout.exerciseNames)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(localization.text(.totalVolume)) \(PBFormat.number(workout.totalVolume))kg")
                        .font(.caption)
                }
                .accessibilityElement(children: .combine)
            }
            .onDelete { offsets in
                let targets = offsets.map { records[$0] }
                for record in targets {
                    recordStore.deleteWorkout(record)
                }
            }
        }
    }
}

struct WorkoutFormView: View {
    @EnvironmentObject private var recordStore: RecordStore
    @EnvironmentObject private var localization: AppLocalization
    @Environment(\.dismiss) private var dismiss

    @State private var performedAt: Date
    @State private var exercises: [WorkoutExerciseDraft] = [WorkoutExerciseDraft(sortOrder: 0)]
    @State private var note = ""

    init(initialDate: Date) {
        _performedAt = State(initialValue: initialDate)
    }

    private var totalSets: Int {
        exercises.reduce(0) { $0 + $1.sets.count }
    }

    private var totalVolume: Double {
        var volume = 0.0
        for exercise in exercises {
            for set in exercise.sets {
                volume += (Double(set.weightText) ?? 0) * Double(Int(set.repsText) ?? 0)
            }
        }
        return volume
    }

    private var canSave: Bool {
        guard performedAt <= Date(), !exercises.isEmpty else { return false }
        return exercises.allSatisfy { exercise in
            !exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !exercise.sets.isEmpty &&
            exercise.sets.allSatisfy { set in
                switch exercise.measurementType {
                case .weightReps:
                    return (Double(set.weightText) ?? -1) >= 0 && (Int(set.repsText) ?? 0) > 0
                case .repsOnly:
                    return (Int(set.repsText) ?? 0) > 0
                case .duration:
                    return (Int(set.durationText) ?? 0) > 0
                }
            }
        }
    }

    var body: some View {
        Form {
            Section(localization.text(.dateTimeSection)) {
                DatePicker(localization.text(.performedAt), selection: $performedAt, in: ...Date())
            }

            Section(localization.text(.currentTotals)) {
                HStack {
                    SummaryMetricView(localization.text(.totalSets), value: "\(totalSets)")
                    SummaryMetricView(localization.text(.totalVolume), value: "\(PBFormat.number(totalVolume))kg")
                }
            }

            Section(localization.text(.exercise)) {
                ForEach($exercises) { $exercise in
                    VStack(alignment: .leading, spacing: 12) {
                        TextField(localization.text(.exerciseName), text: $exercise.name)
                        Picker(localization.text(.measurementType), selection: $exercise.measurementType) {
                            ForEach(WorkoutMeasurementType.allCases) { type in
                                Text(localization.text(type.localizationKey)).tag(type)
                            }
                        }

                        ForEach($exercise.sets) { $set in
                            HStack {
                                if exercise.measurementType == .weightReps {
                                    TextField("kg", text: $set.weightText)
                                        .peakKeyboard(.decimal)
                                    Text("kg")
                                        .foregroundStyle(.secondary)
                                }

                                if exercise.measurementType == .duration {
                                    TextField(localization.text(.seconds), text: $set.durationText)
                                        .peakKeyboard(.number)
                                    Text(localization.text(.seconds))
                                        .foregroundStyle(.secondary)
                                } else {
                                    TextField(localization.text(.reps), text: $set.repsText)
                                        .peakKeyboard(.number)
                                    Text(localization.text(.reps))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { exercise.sets.remove(atOffsets: $0) }

                        Button {
                            exercise.sets.append(exercise.sets.last?.copy(sortOrder: exercise.sets.count) ?? WorkoutSetDraft(sortOrder: exercise.sets.count))
                        } label: {
                            Label(localization.text(.addSet), systemImage: "plus")
                        }
                    }
                    .padding(.vertical, 8)
                }
                .onDelete { exercises.remove(atOffsets: $0) }

                Button {
                    exercises.append(WorkoutExerciseDraft(sortOrder: exercises.count))
                } label: {
                    Label(localization.text(.addExercise), systemImage: "plus")
                }
            }

            Section(localization.text(.noteOptional)) {
                TextField(localization.text(.note), text: $note, axis: .vertical)
                    .lineLimit(2...4)
            }

            if !canSave {
                Section {
                    Text(localization.text(.workoutValidationHint))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .peakScrollableSurface()
        .navigationTitle(localization.text(.recordWorkout))
        .peakInlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(localization.text(.cancel)) { dismiss() }
            }
            SaveToolbar(canSave: canSave) {
                let mappedExercises = exercises.enumerated().map { exerciseIndex, draft in
                    WorkoutExercise(
                        name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                        measurementType: draft.measurementType,
                        sortOrder: exerciseIndex,
                        sets: draft.sets.enumerated().map { setIndex, set in
                            WorkoutSet(
                                weightKg: Double(set.weightText),
                                reps: Int(set.repsText),
                                durationSeconds: Int(set.durationText),
                                sortOrder: setIndex
                            )
                        }
                    )
                }
                recordStore.addWorkout(performedAt: performedAt, exercises: mappedExercises, note: note)
                dismiss()
            }
        }
    }
}

private struct WorkoutExerciseDraft: Identifiable {
    var id = UUID()
    var name = ""
    var measurementType: WorkoutMeasurementType = .weightReps
    var sortOrder: Int
    var sets: [WorkoutSetDraft] = [WorkoutSetDraft(sortOrder: 0)]
}

private struct WorkoutSetDraft: Identifiable {
    var id = UUID()
    var weightText = ""
    var repsText = ""
    var durationText = ""
    var sortOrder: Int

    func copy(sortOrder: Int) -> WorkoutSetDraft {
        WorkoutSetDraft(
            weightText: weightText,
            repsText: repsText,
            durationText: durationText,
            sortOrder: sortOrder
        )
    }
}
