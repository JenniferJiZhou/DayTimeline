import SwiftData

// Versioned schema for both SwiftData stores (the CloudKit-synced store and the
// device-local store). Both stores are opened with `DayTimelineMigrationPlan`.
//
// Rules for changing a @Model:
// - Give every new stored property a default value (or make it optional).
//   CloudKit requires this for synced models, and it keeps lightweight
//   migration possible for local ones.
// - Never rename or retype a synced property. CloudKit schemas can only grow.
// - While the plan has no stages, new models and new defaulted (or optional)
//   properties go straight into `DayTimelineSchemaV1`; SwiftData infers the
//   lightweight migration. Habits were added this way.
// - Once the plan has a stage, the store must match one listed version exactly
//   or it fails to open ("Cannot use staged migration with an unknown model
//   version"). From then on every model change, even one defaulted property,
//   needs a new version, and each older version must list frozen copies of its
//   classes instead of sharing the live ones. Only add a stage for a change
//   lightweight inference cannot handle. See
//   docs/diagnostics/2026-10-17-habits-schema-migration.md.
enum DayTimelineSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            PersistedLifeCategory.self,
            PersistedScheduledEvent.self,
            PersistedActualSession.self,
            PersistedDeadlineCategory.self,
            PersistedDeadlineItem.self,
            PersistedActiveTimer.self,
            PersistedFocusItem.self,
            PersistedPersonalTaskItem.self,
            PersistedPersonalTaskProgressEntry.self,
            PersistedTinyTaskItem.self,
            PersistedAppCaptureTemplate.self,
            PersistedAppCaptureEvent.self,
            PersistedPendingAppSession.self,
            PersistedSharedFocusSession.self,
            PersistedMatrix.self,
            PersistedMatrixPeriod.self,
            PersistedMatrixRow.self,
            PersistedMatrixItem.self,
            PersistedMatrixTransition.self,
            PersistedHabit.self,
            PersistedHabitEntry.self,
        ]
    }
}

enum DayTimelineMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [DayTimelineSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
