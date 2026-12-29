@IsTest
private with sharing class LifecyclePersistenceTest {
  // Persistence tests use system mode to exercise database constraints independently
  // of field permissions. readerCannotWrite exercises the actual user permissions.
  private static Lifecycle__c lifecycle(Integer n) {
    return new Lifecycle__c(
      RecordId__c = 'Test' + String.valueOf(n).leftPad(14, '0'),
      ObjectApiName__c = 'Account',
      ProcessKey__c = 'Sales',
      ProcessVersion__c = 1,
      TotalStages__c = 3,
      CurrentStageKey__c = 'Start',
      Status__c = 'Open'
    );
  }
  private static LifecycleStageHistory__c visit(Id parentId) {
    return new LifecycleStageHistory__c(
      Lifecycle__c = parentId,
      StageKey__c = 'Start',
      EnteredAt__c = System.now(),
      EnteredBy__c = UserInfo.getUserId()
    );
  }
  private static void rejected(SObject row, StatusCode expected) {
    try {
      if (row.Id == null) {
        insert as system row;
      } else {
        update as system row;
      }
      Assert.fail('Expected rejection for ' + row);
    } catch (DmlException ex) {
      Assert.areEqual(expected, ex.getDmlType(0), ex.getMessage());
    }
  }
  private static void invalid(SObject row) {
    rejected(row, StatusCode.FIELD_CUSTOM_VALIDATION_EXCEPTION);
  }
  @IsTest
  static void uniqueAcrossProcessesAndCase() {
    Lifecycle__c original = lifecycle(1);
    insert as system original;
    Lifecycle__c duplicate = lifecycle(1);
    duplicate.ProcessKey__c = 'Other';
    rejected(duplicate, StatusCode.DUPLICATE_VALUE);
    duplicate.RecordId__c = duplicate.RecordId__c.toLowerCase();
    rejected(duplicate, StatusCode.DUPLICATE_VALUE);
  }
  @IsTest
  static void rejectInvalidCreation() {
    Lifecycle__c row = lifecycle(1);
    row.RecordId__c = 'short';
    invalid(row);
    row.RecordId__c = 'Invalid!1234567890';
    invalid(row);
    row = lifecycle(2);
    row.ProcessVersion__c = 0;
    invalid(row);
    row.ProcessVersion__c = 1;
    row.TotalStages__c = -1;
    invalid(row);
    row.TotalStages__c = 1;
    row.Status__c = 'Cancelled';
    invalid(row);
    row.Status__c = 'Completed';
    invalid(row);
  }
  @IsTest
  static void protectIdentityAndFinalState() {
    Lifecycle__c row = lifecycle(1);
    Lifecycle__c other = lifecycle(2);
    insert as system new List<Lifecycle__c>{ row, other };
    invalid(
      new Lifecycle__c(
        Id = row.Id,
        RecordId__c = other.RecordId__c.replace('Test', 'Data')
      )
    );
    invalid(new Lifecycle__c(Id = row.Id, ObjectApiName__c = 'Contact'));
    invalid(new Lifecycle__c(Id = row.Id, ProcessKey__c = 'Other'));
    invalid(new Lifecycle__c(Id = row.Id, ProcessVersion__c = 2));
    invalid(new Lifecycle__c(Id = row.Id, TotalStages__c = 4));
    row.CurrentStageKey__c = 'End';
    row.Status__c = 'Completed';
    other.Status__c = 'Cancelled';
    update as system new List<Lifecycle__c>{ row, other };
    invalid(new Lifecycle__c(Id = row.Id, Status__c = 'Open'));
    invalid(new Lifecycle__c(Id = other.Id, Status__c = 'Completed'));
    invalid(new Lifecycle__c(Id = row.Id, CurrentStageKey__c = 'Start'));
    invalid(new Lifecycle__c(Id = other.Id, CurrentStageKey__c = 'End'));
  }
  @IsTest
  static void repeatedVisitsAndCascade() {
    Lifecycle__c row = lifecycle(1);
    insert as system row;
    LifecycleStageHistory__c first = visit(row.Id);
    insert as system first;
    Assert.areEqual(
      1,
      [
        SELECT OpenStagesCount__c
        FROM Lifecycle__c
        WHERE Id = :row.Id
        WITH SYSTEM_MODE
      ]
      .OpenStagesCount__c,
      'Count the open visit'
    );
    invalid(visit(row.Id));
    first.ExitedAt__c = first.EnteredAt__c;
    update as system first;
    LifecycleStageHistory__c second = visit(row.Id);
    insert as system second;
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM LifecycleStageHistory__c
        WHERE Lifecycle__c = :row.Id
        WITH SYSTEM_MODE
      ],
      'Revisiting preserves both entries'
    );
    delete as system row;
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM LifecycleStageHistory__c
        WHERE Lifecycle__c = :row.Id
        WITH SYSTEM_MODE
      ],
      'Deleting parent removes history'
    );
  }
  @IsTest
  static void protectHistory() {
    Lifecycle__c row = lifecycle(1);
    insert as system row;
    LifecycleStageHistory__c entry = visit(row.Id);
    entry.EnteredBy__c = null;
    invalid(entry);
    entry = visit(row.Id);
    entry.ExitedAt__c = entry.EnteredAt__c.addSeconds(-1);
    invalid(entry);
    entry.ExitedAt__c = null;
    insert as system entry;
    invalid(new LifecycleStageHistory__c(Id = entry.Id, StageKey__c = 'Other'));
    invalid(
      new LifecycleStageHistory__c(
        Id = entry.Id,
        EnteredAt__c = entry.EnteredAt__c.addDays(-1)
      )
    );
    entry.ExitedAt__c = entry.EnteredAt__c.addSeconds(1);
    update as system entry;
    entry.ExitedAt__c = null;
    invalid(entry);
    entry.ExitedAt__c = entry.EnteredAt__c.addSeconds(2);
    invalid(entry);
  }
  @IsTest
  static void bulkInsert() {
    List<Lifecycle__c> rows = new List<Lifecycle__c>();
    for (Integer i = 0; i < 200; i++) {
      rows.add(lifecycle(i));
    }
    Test.startTest();
    insert as system rows;
    List<LifecycleStageHistory__c> entries = new List<LifecycleStageHistory__c>();
    for (Lifecycle__c row : rows) {
      entries.add(visit(row.Id));
    }
    insert as system entries;
    Test.stopTest();
    Assert.areEqual(
      200,
      [
        SELECT COUNT()
        FROM Lifecycle__c
        WHERE Id IN :rows AND OpenStagesCount__c = 1
        WITH SYSTEM_MODE
      ],
      'Each parent has one open visit'
    );
  }
  @IsTest
  static void readerCannotWrite() {
    Id profileId = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Minimum Access - Salesforce'
      WITH USER_MODE
      LIMIT 1
    ]
    .Id;
    User reader = new User(
      ProfileId = profileId,
      Username = 'lc.' +
        UserInfo.getOrganizationId() +
        String.valueOf(System.now().getTime()) +
        '@example.invalid',
      Email = 'reader@example.invalid',
      LastName = 'Reader',
      Alias = 'lcread',
      TimeZoneSidKey = 'America/Sao_Paulo',
      LocaleSidKey = 'pt_BR',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'pt_BR'
    );
    insert as user reader;
    Id psId = [
      SELECT Id
      FROM PermissionSet
      WHERE Name = 'LifecycleRead'
      WITH USER_MODE
      LIMIT 1
    ]
    .Id;
    insert as user new PermissionSetAssignment(
      AssigneeId = reader.Id,
      PermissionSetId = psId
    );
    Lifecycle__c visible = lifecycle(11);
    visible.OwnerId = reader.Id;
    Lifecycle__c hidden = lifecycle(12);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      // Seed both owners in system mode because the reader cannot create records.
      insert as system new List<Lifecycle__c>{ visible, hidden };
      insert as system new List<LifecycleStageHistory__c>{
        visit(visible.Id),
        visit(hidden.Id)
      };
    }
    System.runAs(reader) {
      for (
        Schema.SObjectType obj : new List<Schema.SObjectType>{
          Lifecycle__c.SObjectType,
          LifecycleStageHistory__c.SObjectType
        }
      ) {
        Schema.DescribeSObjectResult info = obj.getDescribe();
        Assert.isTrue(info.isAccessible(), 'Can read ' + info.getName());
        Assert.isFalse(
          info.isCreateable() || info.isUpdateable() || info.isDeletable(),
          'Read only ' + info.getName()
        );
      }
      Assert.isFalse(
        Lifecycle__c.OpenStagesCount__c.getDescribe().isAccessible(),
        'Internal count is hidden'
      );
      Set<Id> parents = new Set<Id>{ visible.Id, hidden.Id };
      List<Lifecycle__c> readable = [
        SELECT
          RecordId__c,
          ObjectApiName__c,
          ProcessKey__c,
          ProcessVersion__c,
          TotalStages__c,
          CurrentStageKey__c,
          Status__c
        FROM Lifecycle__c
        WHERE Id IN :parents
        WITH USER_MODE
      ];
      Assert.areEqual(
        1,
        readable.size(),
        'Private ownership limits the reader'
      );
      Assert.areEqual(
        visible.Id,
        readable[0].Id,
        'Only the owned record is visible'
      );
      List<LifecycleStageHistory__c> history = [
        SELECT
          Lifecycle__c,
          StageKey__c,
          EnteredAt__c,
          EnteredBy__c,
          ExitedAt__c
        FROM LifecycleStageHistory__c
        WHERE Lifecycle__c IN :parents
        WITH USER_MODE
      ];
      Assert.areEqual(1, history.size(), 'History follows parent sharing');
      Assert.areEqual(
        visible.Id,
        history[0].Lifecycle__c,
        'Only the owned history is visible'
      );
      try {
        Lifecycle__c row = lifecycle(1);
        insert as user row;
        Assert.fail('Reader cannot create a Lifecycle');
      } catch (TypeException ex) {
        Assert.isTrue(
          ex.getMessage().contains('Lifecycle__c'),
          'User mode rejects the insert'
        );
      }
    }
  }
}
