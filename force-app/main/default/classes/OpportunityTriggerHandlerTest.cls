@IsTest
private with sharing class OpportunityTriggerHandlerTest {
  // Each opportunity belongs to the user who closes it. System mode replaces the permissions on
  // Opportunity, which are not under test; the custom permission is checked for the running user.
  private static final Integer BULK_SIZE = 200;

  private static String openStage() {
    return stageName(false, false);
  }

  private static String wonStage() {
    return stageName(true, true);
  }

  private static String lostStage() {
    return stageName(true, false);
  }

  private static String stageName(Boolean isClosed, Boolean isWon) {
    return [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsActive = TRUE AND IsClosed = :isClosed AND IsWon = :isWon
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .ApiName;
  }

  private static List<Opportunity> insertOpportunities(
    Integer size,
    String stage
  ) {
    List<Opportunity> records = new List<Opportunity>();
    for (Integer i = 0; i < size; i++) {
      records.add(
        new Opportunity(
          Name = 'Lifecycle ' + i,
          StageName = stage,
          CloseDate = Date.today()
        )
      );
    }
    insert as system records;
    return records;
  }

  private static List<Opportunity> insertWithLifecycle(Integer size) {
    List<Opportunity> records = insertOpportunities(size, openStage());
    LifecycleTestFactory.openLifecycles(records);
    return records;
  }

  private static List<Database.SaveResult> changeStage(
    List<Opportunity> records,
    String stage
  ) {
    List<Opportunity> changes = new List<Opportunity>();
    for (Opportunity record : records) {
      changes.add(new Opportunity(Id = record.Id, StageName = stage));
    }
    return Database.update(changes, false, AccessLevel.SYSTEM_MODE);
  }

  private static Integer countInStage(String stage) {
    return [
      SELECT COUNT()
      FROM Opportunity
      WHERE StageName = :stage
      WITH SYSTEM_MODE
    ];
  }

  private static Integer countCancelledWithClosedHistory() {
    return [
      SELECT COUNT()
      FROM Lifecycle__c
      WHERE Status__c = 'Cancelled' AND OpenStagesCount__c = 0
      WITH SYSTEM_MODE
    ];
  }

  private static void assertBlocked(Database.SaveResult result) {
    Assert.isFalse(result.isSuccess(), 'Winning must fail');
    Assert.areEqual(
      'Complete the Lifecycle before winning this opportunity.',
      result.getErrors()[0].getMessage(),
      'Unexpected message'
    );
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

  private static void assertFinishedLifecycleAllows(String stage) {
    User person = LifecycleTestFactory.createUser(false);
    List<Opportunity> records;
    System.runAs(person) {
      records = insertWithLifecycle(1);
    }
    for (String status : new List<String>{ 'Completed', 'Cancelled' }) {
      Savepoint beforeStatus = Database.setSavepoint();
      Lifecycle__c stored = [
        SELECT Id
        FROM Lifecycle__c
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      stored.Status__c = status;
      update as system stored;
      System.runAs(person) {
        Assert.isTrue(
          changeStage(records, stage)[0].isSuccess(),
          status + ' must allow the closure'
        );
      }
      // The entry was left open on purpose: the closure must not touch it.
      assertLifecycle(status, 1);
      Database.rollback(beforeStatus);
    }
  }

  @IsTest
  static void openLifecycleBlocksWinning() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertWithLifecycle(1);

      Test.startTest();
      Database.SaveResult result = changeStage(records, wonStage())[0];
      Test.stopTest();

      assertBlocked(result);
      Assert.areEqual(1, countInStage(openStage()), 'Must keep the stage');
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void openLifecycleBlocksWinningALostOpportunity() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertOpportunities(1, lostStage());
      LifecycleTestFactory.openLifecycles(records);
      assertBlocked(changeStage(records, wonStage())[0]);
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void losingCancelsTheLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertWithLifecycle(1);

      Test.startTest();
      Database.SaveResult result = changeStage(records, lostStage())[0];
      Test.stopTest();

      Assert.isTrue(result.isSuccess(), 'Losing must be allowed');
    }
    assertLifecycle('Cancelled', 0);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM LifecycleStageHistory__c WITH SYSTEM_MODE],
      'Cancelling must not add entries'
    );
  }

  @IsTest
  static void finishedLifecycleAllowsWinning() {
    assertFinishedLifecycleAllows(wonStage());
  }

  @IsTest
  static void finishedLifecycleAllowsLosing() {
    assertFinishedLifecycleAllows(lostStage());
  }

  @IsTest
  static void opportunityWithoutLifecycleCloses() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      for (String stage : new List<String>{ wonStage(), lostStage() }) {
        changeStage(insertOpportunities(1, openStage()), stage);
        Assert.areEqual(1, countInStage(stage), 'Must be closed as ' + stage);
      }
    }
  }

  @IsTest
  static void overrideWinsAndCancelsTheLifecycle() {
    System.runAs(LifecycleTestFactory.createClosureOverrider()) {
      changeStage(insertWithLifecycle(1), wonStage());
      Assert.areEqual(1, countInStage(wonStage()), 'Must be won');
    }
    assertLifecycle('Cancelled', 0);
  }

  @IsTest
  static void reopeningKeepsACancelledLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertWithLifecycle(1);
      changeStage(records, lostStage());

      changeStage(records, openStage());

      Assert.areEqual(1, countInStage(openStage()), 'Must be open again');
    }
    assertLifecycle('Cancelled', 0);
  }

  @IsTest
  static void reopeningKeepsAnOpenLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertOpportunities(1, lostStage());
      LifecycleTestFactory.openLifecycles(records);

      changeStage(records, openStage());

      Assert.areEqual(1, countInStage(openStage()), 'Must be open again');
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void editingWithoutClosingIgnoresTheLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertWithLifecycle(1);
      update as system new Opportunity(
        Id = records[0].Id,
        NextStep = 'Changed'
      );
      Assert.areEqual(
        'Changed',
        [SELECT NextStep FROM Opportunity WITH SYSTEM_MODE LIMIT 1].NextStep,
        'Other changes must be saved'
      );
    }
    assertLifecycle('Open', 1);
  }

  @IsTest
  static void mixedBulkBlocksOnlyWinsWithAnOpenLifecycle() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertOpportunities(BULK_SIZE, openStage());
      String won = wonStage();
      String lost = lostStage();
      List<Opportunity> withLifecycle = new List<Opportunity>();
      List<Opportunity> changes = new List<Opportunity>();
      // Groups of four: won and lost with a Lifecycle, then won and lost without one.
      for (Integer i = 0; i < BULK_SIZE; i++) {
        if (Math.mod(i, 4) < 2) {
          withLifecycle.add(records[i]);
        }
        changes.add(
          new Opportunity(
            Id = records[i].Id,
            StageName = Math.mod(i, 2) == 0 ? won : lost
          )
        );
      }
      LifecycleTestFactory.openLifecycles(withLifecycle);

      Test.startTest();
      List<Database.SaveResult> results = Database.update(
        changes,
        false,
        AccessLevel.SYSTEM_MODE
      );
      Test.stopTest();

      for (Integer i = 0; i < BULK_SIZE; i++) {
        Assert.areEqual(
          Math.mod(i, 4) != 0,
          results[i].isSuccess(),
          'Only wins with an open Lifecycle may fail: ' + i
        );
      }
    }
    Assert.areEqual(
      BULK_SIZE / 4,
      countCancelledWithClosedHistory(),
      'Only the Lifecycles of lost opportunities must be cancelled'
    );
  }

  @IsTest
  static void losingCancelsInBulk() {
    System.runAs(LifecycleTestFactory.createUser(false)) {
      List<Opportunity> records = insertWithLifecycle(BULK_SIZE);

      Test.startTest();
      changeStage(records, lostStage());
      Test.stopTest();

      Assert.areEqual(BULK_SIZE, countInStage(lostStage()), 'All must be lost');
    }
    Assert.areEqual(BULK_SIZE, countCancelledWithClosedHistory(), 'Cancelled');
  }

  @IsTest
  static void overrideWinsInBulk() {
    System.runAs(LifecycleTestFactory.createClosureOverrider()) {
      List<Opportunity> records = insertWithLifecycle(BULK_SIZE);

      Test.startTest();
      changeStage(records, wonStage());
      Test.stopTest();

      Assert.areEqual(BULK_SIZE, countInStage(wonStage()), 'All must be won');
    }
    Assert.areEqual(BULK_SIZE, countCancelledWithClosedHistory(), 'Cancelled');
  }
}
