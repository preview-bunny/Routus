import CoreData
import Foundation

/// 장소별 즐겨찾기를 기기의 SQLite 저장소에 보관한다.
@MainActor
final class CoreDataFavoritesStore {
  /// 저장 모델에서 사용하는 엔티티와 속성 이름을 정의한다.
  private enum Record {
    /// 즐겨찾기 엔티티 이름이다.
    static let name = "FavoritePlaceRecord"
    /// 장소 고유 식별자를 담는 속성 이름이다.
    static let placeID = "placeID"
    /// 장소 JSON을 담는 속성 이름이다.
    static let placeData = "placeData"
    /// 추천 활동 JSON을 담는 속성 이름이다.
    static let recommendationData = "recommendationData"
    /// 최종 저장 시각을 담는 속성 이름이다.
    static let updatedAt = "updatedAt"
  }

  /// 메인 큐에서 즐겨찾기 레코드를 조회하고 변경한다.
  private let context: NSManagedObjectContext

  /// 지정한 파일에 즐겨찾기 저장소를 연다.
  ///
  /// 저장 파일이 없으면 새로 만들고, 메인 큐에서 읽고 쓸 수 있게 연결한다.
  ///
  /// - Parameter storeURL: SQLite 파일의 위치. 생략하면 앱의 기본 즐겨찾기 경로를 사용한다.
  /// - Throws: 데이터베이스 디렉터리를 만들거나 저장소를 열 수 없을 때 발생한다.
  init(storeURL: URL? = nil) throws {
    /// 실제로 열거나 생성할 SQLite 파일의 위치다.
    let url = storeURL ?? URL.applicationSupportDirectory
      .appendingPathComponent("RoutusFavorites.sqlite")

    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    /// 영속 저장소를 데이터 모델과 연결한다.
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

  /// 장소당 한 건만 허용하는 저장 모델을 구성한다.
  ///
  /// - Returns: 장소별 고유 제약이 설정된 즐겨찾기 데이터 모델.
  private static func makeModel() -> NSManagedObjectModel {
    /// 장소와 선택적인 추천 활동을 보관하는 엔티티다.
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

    /// 즐겨찾기 엔티티를 등록할 모델이다.
    let model = NSManagedObjectModel()
    model.entities = [entity]
    return model
  }

  /// 저장 속성의 이름과 자료형 및 필수 여부를 설정한다.
  ///
  /// - Parameters:
  ///   - name: 속성의 이름.
  ///   - type: 저장할 값의 Core Data 자료형.
  ///   - optional: 값이 없는 레코드를 허용할지 여부.
  /// - Returns: 엔티티 속성에 추가할 설명 객체.
  private static func attribute(
    _ name: String,
    type: NSAttributeType,
    optional: Bool = false
  ) -> NSAttributeDescription {
    /// 엔티티에 추가할 속성 설명이다.
    let attribute = NSAttributeDescription()
    attribute.name = name
    attribute.attributeType = type
    attribute.isOptional = optional
    return attribute
  }
}

/// 활동 저장 시각은 공통 장소 모델 밖에서만 사용한다.
extension CoreDataFavoritesStore {
  /// 현재 남은 추천 활동의 유형과 마지막 저장 시각을 조회한다.
  ///
  /// - Returns: 유형을 확인할 수 있는 장소당 한 건의 신호다.
  /// - Throws: 저장된 활동을 조회하거나 해석하지 못하면 발생한다.
  func savedActivityTypes() throws -> [(String, Date)] {
    /// 일반 장소만 저장한 항목은 제외한다.
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.predicate = NSPredicate(format: "%K != nil", Record.recommendationData)
    return try self.context
      .fetch(request)
      .compactMap { record in
        guard
          let data = record.value(forKey: Record.recommendationData) as? Data,
          let date = record.value(forKey: Record.updatedAt) as? Date,
          let type = try JSONDecoder().decode(Recommendation.self, from: data).activityType
        else {
          return nil
        }

        return (type, date)
      }
  }
}

// MARK: - FavoritesEditingStore

/// 저장한 즐겨찾기의 삭제 기능을 제공한다.
extension CoreDataFavoritesStore: FavoritesEditingStore {
  /// 지정한 장소들을 한 번에 삭제한다.
  ///
  /// 삭제 결과를 저장하지 못하면 변경을 되돌린다.
  ///
  /// - Parameter placeIDs: 삭제할 장소의 고유 식별자 집합.
  /// - Throws: 삭제할 레코드를 조회하거나 삭제 결과를 저장하지 못하면 발생한다.
  func delete(placeIDs: Set<String>) throws {
    guard !placeIDs.isEmpty else { return }

    /// 삭제할 장소 식별자에 해당하는 레코드를 찾는다.
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.predicate = NSPredicate(format: "%K IN %@", Record.placeID, Array(placeIDs))
    /// 저장소에서 삭제할 레코드 목록이다.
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

/// 즐겨찾기의 읽기와 저장을 구현한다.
extension CoreDataFavoritesStore: FavoritesStore {
  /// 즐겨찾기를 최근 저장 순으로 복원한다.
  ///
  /// - Returns: 저장한 장소와 추천 활동을 묶은 목록.
  /// - Throws: 저장소 조회 또는 장소와 활동의 복원에 실패하면 발생한다.
  func loadFavorites() throws -> [FavoritePlace] {
    /// 최종 저장 시각의 내림차순으로 레코드를 조회한다.
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.sortDescriptors = [NSSortDescriptor(key: Record.updatedAt, ascending: false)]
    /// 현재 및 이전 버전의 장소 JSON을 읽는다.
    let decoder = JSONDecoder()
    // 최초 저장 형식의 imageURL도 공통 모델의 imageUrl 키로 읽는다.
    decoder.keyDecodingStrategy = .custom { path in
      /// 현재 읽고 있는 JSON 필드의 키다.
      let key = path[path.count - 1]
      return key.stringValue == "imageURL" ? StoredImageKey.imageUrl : key
    }

    return try self.context
      .fetch(request)
      .map { record in
        guard
          let data = record.value(forKey: Record.placeData) as? Data
        else {
          throw CocoaError(.fileReadCorruptFile)
        }

        /// 저장된 JSON에서 복원한 장소다.
        let place = try decoder.decode(Place.self, from: data)
        /// 함께 저장한 추천 활동의 JSON 데이터다.
        let recommendationData = record.value(forKey: Record.recommendationData) as? Data

        /// 장소와 함께 복원할 추천 활동이다.
        let recommendation = try recommendationData.map { data in
          try decoder.decode(Recommendation.self, from: data)
        }

        return FavoritePlace(place: place, recommendation: recommendation)
      }
  }

  /// 같은 식별자의 레코드를 갱신하거나 새로 만든다.
  ///
  /// 새 추천을 저장하면 활동을 교체하고 일반 장소만 저장하면 이전 활동을 유지한다.
  ///
  /// - Parameters:
  ///   - place: 화면에 표시하거나 저장할 장소.
  ///   - recommendation: 장소에 연결된 추천 활동. 일반 장소에는 값이 없을 수 있다.
  /// - Throws: 장소나 활동을 인코딩하거나 저장소를 갱신하지 못하면 발생한다.
  func save(_ place: Place, recommendation: Recommendation?) throws {
    /// 같은 장소의 기존 레코드를 찾는다.
    let request = NSFetchRequest<NSManagedObject>(entityName: Record.name)
    request.predicate = NSPredicate(format: "%K == %@", Record.placeID, place.id)
    request.fetchLimit = 1

    /// 장소와 추천 활동을 JSON으로 변환한다.
    let encoder = JSONEncoder()
    /// 저장할 장소의 JSON 데이터다.
    let placeData = try encoder.encode(place)
    /// 저장할 추천 활동의 선택적 JSON 데이터다.
    let recommendationData = try recommendation.map { try encoder.encode($0) }

    /// 이번에 갱신하거나 추가할 즐겨찾기 레코드다.
    let record = try self.context.fetch(request).first
      ?? NSEntityDescription.insertNewObject(forEntityName: Record.name, into: self.context)

    record.setValue(place.id, forKey: Record.placeID)
    record.setValue(placeData, forKey: Record.placeData)

    if let recommendationData {
      record.setValue(recommendationData, forKey: Record.recommendationData)
    }
    // 일반 장소 정보만 다시 저장해도 과거 활동의 가점이 되살아나지 않도록 한다.
    if recommendationData != nil || record.isInserted {
      record.setValue(Date(), forKey: Record.updatedAt)
    }

    do {
      try self.context.save()
    } catch {
      self.context.rollback()
      throw error
    }
  }
}

/// 이전 버전의 사진 주소를 읽는 데 사용하는 키를 정의한다.
private enum StoredImageKey: String, CodingKey {
  /// 공통 모델에서 사용하는 사진 주소 필드다.
  case imageUrl
}
