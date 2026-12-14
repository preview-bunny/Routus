import CoreData
import Foundation

@MainActor
final class CoreDataFavoritesStore {
  private enum Record {
    static let name = "FavoritePlaceRecord"
    static let placeID = "placeID"
    static let placeData = "placeData"
    static let recommendationData = "recommendationData"
    static let updatedAt = "updatedAt"
  }

  private let context: NSManagedObjectContext

  init(storeURL: URL? = nil) throws {
    let url = storeURL ?? URL.applicationSupportDirectory
      .appendingPathComponent("RoutusFavorites.sqlite")
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: Self.makeModel())
    _ = try coordinator.addPersistentStore(
      type: .sqlite,
      at: url,
      options: [
        NSMigratePersistentStoresAutomaticallyOption: true,
        NSInferMappingModelAutomaticallyOption: true
      ]
    )
    self.context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
    self.context.persistentStoreCoordinator = coordinator
  }

  private static func makeModel() -> NSManagedObjectModel {
    let entity = NSEntityDescription()
    entity.name = Record.name
    entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    entity.properties = [
      Self.attribute(Record.placeID, type: .stringAttributeType),
      Self.attribute(Record.placeData, type: .binaryDataAttributeType),
      Self.attribute(Record.recommendationData, type: .binaryDataAttributeType, optional: true),
      Self.attribute(Record.updatedAt, type: .dateAttributeType)
    ]
    entity.uniquenessConstraints = [[Record.placeID]]

    let model = NSManagedObjectModel()
    model.entities = [entity]
    return model
  }

  private static func attribute(
    _ name: String,
    type: NSAttributeType,
    optional: Bool = false
  ) -> NSAttributeDescription {
    let attribute = NSAttributeDescription()
    attribute.name = name
    attribute.attributeType = type
    attribute.isOptional = optional
    return attribute
  }
}

// MARK: - FavoritesEditingStore

extension CoreDataFavoritesStore: FavoritesEditingStore {
  func delete(placeIDs: Set<String>) throws {
    guard !placeIDs.isEmpty else { return }

    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.predicate = NSPredicate(format: "%K IN %@", Record.placeID, Array(placeIDs))
    let records = try self.context.fetch(request)
    records.forEach(self.context.delete)

    do {
      try self.context.save()
    } catch {
      self.context.rollback()
      throw error
    }
  }
}

// MARK: - FavoritesStore

extension CoreDataFavoritesStore: FavoritesStore {
  func loadFavorites() throws -> [FavoritePlace] {
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.sortDescriptors = [NSSortDescriptor(key: Record.updatedAt, ascending: false)]
    let decoder = JSONDecoder()

    return try self.context.fetch(request).map { record in
      guard let data = record.value(forKey: Record.placeData) as? Data else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let place = try decoder.decode(Place.self, from: data)
      let recommendationData = record.value(forKey: Record.recommendationData) as? Data
      let recommendation = try recommendationData.map {
        try decoder.decode(Recommendation.self, from: $0)
      }
      return FavoritePlace(place: place, recommendation: recommendation)
    }
  }

  func save(_ place: Place, recommendation: Recommendation?) throws {
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.predicate = NSPredicate(format: "%K == %@", Record.placeID, place.id)
    request.fetchLimit = 1

    let encoder = JSONEncoder()
    let placeData = try encoder.encode(place)
    let recommendationData = try recommendation.map { try encoder.encode($0) }
    let record = try self.context.fetch(request).first
      ?? NSEntityDescription.insertNewObject(forEntityName: Record.name, into: self.context)
    record.setValue(place.id, forKey: Record.placeID)
    record.setValue(placeData, forKey: Record.placeData)

    // Keep the first activity until the team agrees how to handle a different activity.
    if let recommendationData, record.value(forKey: Record.recommendationData) == nil {
      record.setValue(recommendationData, forKey: Record.recommendationData)
    }
    record.setValue(Date(), forKey: Record.updatedAt)

    do {
      try self.context.save()
    } catch {
      self.context.rollback()
      throw error
    }
  }
}
