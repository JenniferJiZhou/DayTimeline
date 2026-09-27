import SwiftData

// Versioned schema for both SwiftData stores (the CloudKit-synced store and the
// device-local store). Opening the container with `DayTimelineMigrationPlan`
// means a model change is migrated by an explicit stage instead of relying on
// SwiftData to infer it; an inferred migration that fails leaves the stores
// unopenable.
//
// Rules for changing a @Model:
// - Give every new stored property a default value (or make it optional).
//   CloudKit requires this for synced models, and it keeps lightweight
//   migration possible for local ones.
// - Never rename or retype a synced property. CloudKit schemas can only grow.
// - For any change beyond adding a defaulted property: freeze the current
//   model classes as nested types inside `DayTimelineSchemaV1`, add a
//   `DayTimelineSchemaV2` listing the new classes, and add a stage to
//   `DayTimelineMigrationPlan`.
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
