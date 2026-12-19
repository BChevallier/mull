import SwiftData
import Testing

@testable import JournalCore

/// iCloud sync (CloudKit) is switched on later. These rules keep that a configuration change
/// instead of a data migration, so every model added later is checked here automatically.
@Suite struct CloudKitCompatibilityTests {
  let entities = Schema(JournalSchema.models).entities

  @Test func noAttributeIsUnique() {
    for entity in entities {
      for attribute in entity.attributes {
        #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) must not be unique")
      }
    }
  }

  @Test func everyAttributeIsOptionalOrHasADefault() {
    for entity in entities {
      for attribute in entity.attributes {
        #expect(
          attribute.isOptional || attribute.defaultValue != nil,
          "\(entity.name).\(attribute.name) needs a default or must be optional")
      }
    }
  }

  @Test func everyRelationshipIsOptional() {
    for entity in entities {
      for relationship in entity.relationships {
        #expect(
          relationship.isOptional, "\(entity.name).\(relationship.name) must be optional")
      }
    }
  }
}
