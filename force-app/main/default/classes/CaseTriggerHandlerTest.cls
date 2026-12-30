@IsTest
private with sharing class CaseTriggerHandlerTest {
  // Each case belongs to the user who closes it. System mode replaces the permissions on Case, which
  // are not under test; the custom permission is always checked for the running user.
  private static final Integer BULK_SIZE = 200;

  private static String closedStatus() {
    return [
      SELECT ApiName
      FROM CaseStatus
      WHERE IsClosed = TRUE
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .ApiName;
  }

  private static String openStatus() {
    return [
      SELECT ApiName
      FROM CaseStatus
      WHERE IsClosed = FALSE
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .ApiName;
  }

  private static List<Case> insertCases(Integer size) {
    List<Case> records = new List<Case>();
    for (Integer i = 0; i < size; i++) {
      records.add(new Case(Subject = 'Lifecycle ' + i));
    }
    insert as system records;
    return records;
  }

  private static void openLifecycles(List<Case> records) {
    List<Lifecycle__c> lifecycles = new List<Lifecycle__c>();
    for (Case record : records) {
      lifecycles.add(
        new Lifecycle__c(
          RecordId__c = record.Id,
          ObjectApiName__c = 'Case',
          ProcessKey__c = 'Support',
          ProcessVersion__c = 1,
          TotalStages__c = 2,
          CurrentStageKey__c = 'first',
          Status__c = 'Open'
        )
      );
    }
    new LifecycleWriter().insertWithFirstEntry(lifecycles);
  }

  private static List<Database.SaveResult> changeStatus(
    List<Case> records,
    String status
  ) {
    List<Case> changes = new List<Case>();
    for (Case record : records) {
      changes.add(new Case(Id = record.Id, Status = status));
    }
    return Database.update(changes, false, AccessLevel.SYSTEM_MODE);
  }

  private static Integer countClosedCases() {
    return [SELECT COUNT() FROM Case WHERE IsClosed = TRUE WITH SYSTEM_MODE];
  }

  // Lifecycles are private, so the checks run outside runAs, as the user who runs the tests.
  private static void assertLifecycle(String status, Integer openEntries) {
    Lifecycle__c stored = [
      SELECT Status__c, CurrentStageKey__c, OpenStagesCount__c
      FROM Lifecycle__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    Assert.areEqual(status, stored.Status__c, 'Unexpected status');
    Assert.areEqual('first', stored.CurrentStageKey__c, 'Must keep the stage');
    Assert.areEqual(openEntries, stored.OpenStagesCount__c, 'Open entries');
  }

  private static void setLifecycleStatus(String status) {
    Lifecycle__c stored = [
      SELECT Id
      FROM Lifecycle__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    stored.Status__c = status;
    update as system stored;
  }

  @IsTest
  static void openLifecycleBlocksTheClosure() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Case> records = insertCases(1);
      openLifecycles(records);

      Test.startTest();
      Database.SaveResult result = changeStatus(records, closedStatus())[0];
      Test.stopTest();

      Assert.isFalse(result.isSuccess(), 'The closure must fail');
      Assert.areEqual(
        'Complete the Lifecycle before closing this case.',
        result.getErrors()[0].getMessage(),
        'Unexpected message'
      );
      Assert.areEqual(0, countClosedCases(), 'The case must remain open');
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void finishedLifecycleAllowsTheClosure() {
    User person = LifecycleTestFactory.createUser(false);
    List<Case> records;
    System.runAs(person) {
      records = insertCases(1);
      openLifecycles(records);
    }
    for (String status : new List<String>{ 'Completed', 'Cancelled' }) {
      Savepoint beforeStatus = Database.setSavepoint();
      setLifecycleStatus(status);
      System.runAs(person) {
        Assert.isTrue(
          changeStatus(records, closedStatus())[0].isSuccess(),
          status + ' must allow the closure'
        );
      }
      assertLifecycle(status, 1);
      Database.rollback(beforeStatus);
    }
  }

  @IsTest
  static void caseWithoutLifecycleCloses() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      changeStatus(insertCases(1), closedStatus());
      Assert.areEqual(1, countClosedCases(), 'The case must be closed');
    }
  }

  @IsTest
  static void overrideClosesTheCaseAndCancelsTheLifecycle() {
    System.runAs(LifecycleTestFactory.createClosureOverrider()) {
      List<Case> records = insertCases(1);
      openLifecycles(records);
      changeStatus(records, closedStatus());
      Assert.areEqual(1, countClosedCases(), 'The case must be closed');
    }
    assertLifecycle('Cancelled', 0);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM LifecycleStageHistory__c WITH SYSTEM_MODE],
      'Cancelling must not add entries'
    );
  }

  @IsTest
  static void overrideWorksWithoutAnOpenEntry() {
    User person = LifecycleTestFactory.createClosureOverrider();
    List<Case> records;
    System.runAs(person) {
      records = insertCases(1);
      openLifecycles(records);
    }
    LifecycleStageHistory__c entry = [
      SELECT Id, EnteredAt__c
      FROM LifecycleStageHistory__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    entry.ExitedAt__c = entry.EnteredAt__c;
    update as system entry;

    System.runAs(person) {
      Assert.isTrue(
        changeStatus(records, closedStatus())[0].isSuccess(),
        'An inconsistent history must not block the override'
      );
    }
    assertLifecycle('Cancelled', 0);
  }

  @IsTest
  static void reopeningKeepsTheLifecycle() {
    System.runAs(LifecycleTestFactory.createClosureOverrider()) {
      List<Case> records = insertCases(1);
      openLifecycles(records);
      changeStatus(records, closedStatus());

      changeStatus(records, openStatus());

      Assert.areEqual(0, countClosedCases(), 'The case must be open again');
    }
    assertLifecycle('Cancelled', 0);
  }

  @IsTest
  static void openChangesIgnoreTheLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Case> records = insertCases(1);
      openLifecycles(records);
      update as system new Case(Id = records[0].Id, Subject = 'Changed');
      Assert.areEqual(
        'Changed',
        [SELECT Subject FROM Case WITH SYSTEM_MODE LIMIT 1].Subject,
        'Other changes must be saved'
      );
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void editingAClosedCaseIsAllowed() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Case> records = insertCases(1);
      changeStatus(records, closedStatus());
      openLifecycles(records);
      update as system new Case(Id = records[0].Id, Subject = 'Changed');
      Assert.areEqual(1, countClosedCases(), 'The case must remain closed');
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void onlyOpenLifecyclesFailInBulk() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Case> records = insertCases(BULK_SIZE);
      List<Case> withLifecycle = new List<Case>();
      for (Integer i = 0; i < BULK_SIZE; i += 2) {
        withLifecycle.add(records[i]);
      }
      openLifecycles(withLifecycle);

      Test.startTest();
      List<Database.SaveResult> results = changeStatus(records, closedStatus());
      Test.stopTest();

      for (Integer i = 0; i < BULK_SIZE; i++) {
        Assert.areEqual(
          Math.mod(i, 2) == 1,
          results[i].isSuccess(),
          'Only cases with an open Lifecycle may fail: ' + i
        );
      }
      Assert.areEqual(BULK_SIZE / 2, countClosedCases(), 'Closed cases');
    }
  }

  @IsTest
  static void overrideCancelsInBulk() {
    System.runAs(LifecycleTestFactory.createClosureOverrider()) {
      List<Case> records = insertCases(BULK_SIZE);
      openLifecycles(records);

      Test.startTest();
      changeStatus(records, closedStatus());
      Test.stopTest();

      Assert.areEqual(BULK_SIZE, countClosedCases(), 'All must be closed');
    }
    Assert.areEqual(
      BULK_SIZE,
      [
        SELECT COUNT()
        FROM Lifecycle__c
        WHERE Status__c = 'Cancelled' AND OpenStagesCount__c = 0
        WITH SYSTEM_MODE
      ],
      'All must be cancelled with a closed history'
    );
  }
}
