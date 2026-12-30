@IsTest
private with sharing class LifecycleServiceAdvanceTest {
  // Test data and checks use system mode; the runAs tests exercise the user's real permissions.
  private static final String PROCESS_NAME = 'Sales';
  private static final Integer BULK_SIZE = 200;

  /** Stands in for the Custom Metadata: "first" blocks, "second" only warns, "third" is the last. */
  private class ProcessStub implements ILifecycleProcessService {
    public LifecycleProcessConfig getActiveVersion(
      String processName,
      Schema.SObjectType objectType
    ) {
      return getVersion(processName, 1, objectType);
    }

    public LifecycleProcessConfig getVersion(
      String processName,
      Integer version,
      Schema.SObjectType objectType
    ) {
      LifecycleProcessConfig config = (LifecycleProcessConfig) JSON.deserialize(
        '{"stages":[' +
          '{"key":"first","blockOnPending":true,"fields":[{"apiName":"Description","required":true}]},' +
          '{"key":"second","blockOnPending":false,"fields":[{"apiName":"Site","required":true}]},' +
          '{"key":"third","blockOnPending":true,"fields":[]}]}',
        LifecycleProcessConfig.class
      );
      config.processName = processName;
      config.version = version;
      return config;
    }

    public Map<String, LifecycleProcessConfig> getVersions(
      Map<String, Set<Integer>> versionsByProcess,
      Schema.SObjectType objectType
    ) {
      Map<String, LifecycleProcessConfig> configs = new Map<String, LifecycleProcessConfig>();
      for (String processName : versionsByProcess.keySet()) {
        for (Integer version : versionsByProcess.get(processName)) {
          configs.put(
            LifecycleProcessConfig.keyOf(processName, version),
            getVersion(processName, version, objectType)
          );
        }
      }
      return configs;
    }
  }

  /** Behaves as if another transaction held the lock. */
  private class LockedSelectorStub implements ILifecycleSelector {
    public List<Lifecycle__c> selectByRecordIds(Set<Id> recordIds) {
      return new LifecycleSelector().selectByRecordIds(recordIds);
    }

    public List<Lifecycle__c> selectByRecordIdsForUpdate(Set<Id> recordIds) {
      throw new QueryException('Record Currently Unavailable');
    }
  }

  @TestSetup
  static void createAccounts() {
    List<Account> accounts = new List<Account>();
    for (Integer i = 0; i < BULK_SIZE; i++) {
      accounts.add(
        new Account(Name = 'Lifecycle ' + i, Description = 'Filled')
      );
    }
    insert as system accounts;
  }

  private static Set<Id> accountIds(Integer size) {
    return new Map<Id, Account>(
        [SELECT Id FROM Account WITH SYSTEM_MODE ORDER BY Name LIMIT :size]
      )
      .keySet()
      .clone();
  }

  private static ILifecycleService newService() {
    return new LifecycleService(
      new LifecycleSelector(),
      new ProcessStub(),
      new LifecyclePendingService()
    );
  }

  private static Id openOne() {
    Id recordId = accountIds(1).iterator().next();
    newService().getOrCreate(new Set<Id>{ recordId }, PROCESS_NAME);
    return recordId;
  }

  private static LifecycleState advanceOne(Id recordId, String expectedStage) {
    return newService()
      .advance(new Map<Id, String>{ recordId => expectedStage }, PROCESS_NAME)
      .get(recordId);
  }

  private static void assertRefused(
    Id recordId,
    String expectedStage,
    String messagePart
  ) {
    try {
      advanceOne(recordId, expectedStage);
      Assert.fail('Expected LifecycleAdvanceException');
    } catch (LifecycleAdvanceException e) {
      Assert.isTrue(e.getMessage().contains(messagePart), e.getMessage());
    }
  }

  private static Lifecycle__c storedLifecycle() {
    return [
      SELECT Id, CurrentStageKey__c, Status__c, OpenStagesCount__c
      FROM Lifecycle__c
      WITH SYSTEM_MODE
    ];
  }

  private static void assertStored(
    String stageKey,
    String status,
    Integer openEntries,
    Integer totalEntries
  ) {
    Lifecycle__c stored = storedLifecycle();
    Assert.areEqual(stageKey, stored.CurrentStageKey__c, 'Unexpected stage');
    Assert.areEqual(status, stored.Status__c, 'Unexpected status');
    Assert.areEqual(openEntries, stored.OpenStagesCount__c, 'Open entries');
    Assert.areEqual(
      totalEntries,
      [SELECT COUNT() FROM LifecycleStageHistory__c WITH SYSTEM_MODE],
      'History entries'
    );
  }

  private static void setLifecycle(String stageKey, String status) {
    update as system new Lifecycle__c(
      Id = storedLifecycle().Id,
      CurrentStageKey__c = stageKey,
      Status__c = status
    );
  }

  @IsTest
  static void advanceClosesTheEntryAndOpensTheNext() {
    Id recordId = openOne();

    Test.startTest();
    LifecycleState state = advanceOne(recordId, 'first');
    Test.stopTest();

    Assert.areEqual('second', state.currentStageKey, 'Must return next stage');
    Assert.areEqual('Open', state.status, 'Must remain open');
    Assert.areEqual(3, state.stages.size(), 'Must return the stages');
    Assert.isTrue(state.canEdit, 'Who advances can edit');
    Assert.isTrue(state.stages[0].blockOnPending, 'First stage must block');
    Assert.isFalse(state.stages[1].blockOnPending, 'Second must not block');
    Assert.areEqual(
      'Site',
      state.pending.fields[0].apiName,
      'Pending fields must be those of the new stage'
    );
    assertStored('second', 'Open', 1, 2);
    Map<String, LifecycleStageHistory__c> entries = new Map<String, LifecycleStageHistory__c>();
    for (LifecycleStageHistory__c entry : [
      SELECT StageKey__c, EnteredAt__c, ExitedAt__c, EnteredBy__c
      FROM LifecycleStageHistory__c
      WITH SYSTEM_MODE
    ]) {
      entries.put(entry.StageKey__c, entry);
    }
    Assert.areEqual(
      entries.get('first').ExitedAt__c,
      entries.get('second').EnteredAt__c,
      'There must be no gap between the entries'
    );
    Assert.isNull(entries.get('second').ExitedAt__c, 'New entry must be open');
    Assert.areEqual(
      UserInfo.getUserId(),
      entries.get('second').EnteredBy__c,
      'Wrong user'
    );
  }

  @IsTest
  static void pendingFieldBlocksTheAdvance() {
    Id recordId = openOne();
    update as system new Account(Id = recordId, Description = null);
    assertRefused(recordId, 'first', 'pending required fields');
    assertStored('first', 'Open', 1, 1);
  }

  @IsTest
  static void nonBlockingStageAdvancesWithPendingFields() {
    Id recordId = openOne();
    LifecycleState state = advanceOne(recordId, 'first');
    Assert.isTrue(state.pending.hasAny(), 'Site must be pending');
    Assert.areEqual(
      'third',
      advanceOne(recordId, 'second').currentStageKey,
      'Pending fields must not block this stage'
    );
  }

  @IsTest
  static void lastStageCompletesTheLifecycle() {
    Id recordId = openOne();
    advanceOne(recordId, 'first');
    advanceOne(recordId, 'second');

    LifecycleState state = advanceOne(recordId, 'third');

    Assert.areEqual('Completed', state.status, 'Must be completed');
    Assert.areEqual('third', state.currentStageKey, 'Must keep the last stage');
    Assert.isNull(state.pending, 'A completed Lifecycle has nothing pending');
    assertStored('third', 'Completed', 0, 3);
  }

  @IsTest
  static void closedLifecycleCannotAdvance() {
    for (String status : new List<String>{ 'Completed', 'Cancelled' }) {
      Savepoint beforeStatus = Database.setSavepoint();
      Id recordId = openOne();
      setLifecycle('first', status);
      assertRefused(recordId, 'first', 'already closed');
      assertStored('first', status, 1, 1);
      Database.rollback(beforeStatus);
    }
  }

  @IsTest
  static void changedStageIsRefused() {
    Id recordId = openOne();
    advanceOne(recordId, 'first');
    assertRefused(recordId, 'first', 'already changed the stage');
    assertRefused(recordId, 'third', 'already changed the stage');
    assertRefused(recordId, null, 'already changed the stage');
    assertStored('second', 'Open', 1, 2);
  }

  @IsTest
  static void lockedLifecycleAsksToTryAgain() {
    Id recordId = openOne();
    ILifecycleService service = new LifecycleService(
      new LockedSelectorStub(),
      new ProcessStub(),
      new LifecyclePendingService()
    );
    try {
      service.advance(new Map<Id, String>{ recordId => 'first' }, PROCESS_NAME);
      Assert.fail('Expected LifecycleAdvanceException');
    } catch (LifecycleAdvanceException e) {
      Assert.isTrue(e.getMessage().contains('Try again'), e.getMessage());
    }
  }

  @IsTest
  static void recordWithoutLifecycleIsRefused() {
    assertRefused(accountIds(1).iterator().next(), 'first', 'no Lifecycle');
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Lifecycle__c WITH SYSTEM_MODE],
      'Advancing must not create a Lifecycle'
    );
  }

  @IsTest
  static void stageMissingFromConfigurationMovesNothing() {
    Id recordId = openOne();
    setLifecycle('removed', 'Open');
    try {
      advanceOne(recordId, 'removed');
      Assert.fail('Expected LifecycleConfigException');
    } catch (LifecycleConfigException e) {
      Assert.isTrue(e.getMessage().contains('"removed"'), e.getMessage());
    }
    assertStored('removed', 'Open', 1, 1);
  }

  @IsTest
  static void historyOfAnotherStageMovesNothing() {
    Id recordId = openOne();
    setLifecycle('second', 'Open');
    assertRefused(recordId, 'second', 'does not match');
    assertStored('second', 'Open', 1, 1);
  }

  @IsTest
  static void missingOpenEntryMovesNothing() {
    Id recordId = openOne();
    LifecycleStageHistory__c entry = [
      SELECT Id
      FROM LifecycleStageHistory__c
      WITH SYSTEM_MODE
    ];
    entry.ExitedAt__c = System.now().addMinutes(1);
    update as system entry;
    assertRefused(recordId, 'first', 'does not match');
    assertStored('first', 'Open', 0, 1);
  }

  @IsTest
  static void editorAdvancesALifecycleCreatedBySomeoneElse() {
    User editor = LifecycleTestFactory.createAccountEditor();
    Id recordId = openOne();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update as system new Account(Id = recordId, OwnerId = editor.Id);
    }

    System.runAs(editor) {
      Assert.areEqual(
        'second',
        advanceOne(recordId, 'first').currentStageKey,
        'Edit access to the record must be enough'
      );
      // Site is hidden from this user, but it must still be reported.
      Assert.isNotNull(
        newService()
          .getOrCreate(new Set<Id>{ recordId }, PROCESS_NAME)
          .get(recordId)
          .pending.hiddenFieldWarning,
        'The hidden field must be pending'
      );
    }
    assertStored('second', 'Open', 1, 2);
  }

  @IsTest
  static void readerCannotAdvance() {
    User reader = LifecycleTestFactory.createUser(true);
    Id recordId = openOne();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update as system new Account(Id = recordId, OwnerId = reader.Id);
    }
    assertAccessDenied(reader, recordId);
  }

  @IsTest
  static void editorWithoutAccessToTheRecordCannotAdvance() {
    User editor = LifecycleTestFactory.createAccountEditor();
    Id recordId = openOne();
    Boolean hasAccess;
    System.runAs(editor) {
      hasAccess = [
        SELECT RecordId, HasEditAccess
        FROM UserRecordAccess
        WHERE UserId = :editor.Id AND RecordId = :recordId
        WITH SYSTEM_MODE
      ]
      .HasEditAccess;
    }
    // Orgs with public read/write accounts give everyone access to the record.
    if (!hasAccess) {
      assertAccessDenied(editor, recordId);
    }
    Assert.isNotNull(hasAccess, 'The access must be known');
  }

  private static void assertAccessDenied(User person, Id recordId) {
    System.runAs(person) {
      try {
        advanceOne(recordId, 'first');
        Assert.fail('Expected LifecycleAccessException');
      } catch (LifecycleAccessException e) {
        Assert.isTrue(e.getMessage().contains('edit'), e.getMessage());
      }
    }
    assertStored('first', 'Open', 1, 1);
  }

  @IsTest
  static void failedWriteRollsBackEverything() {
    openOne();
    List<LifecycleStageHistory__c> openEntries = [
      SELECT Id
      FROM LifecycleStageHistory__c
      WITH SYSTEM_MODE
    ];
    try {
      new LifecycleWriter()
        .saveTransition(
          new List<Lifecycle__c>{
            new Lifecycle__c(
              Id = storedLifecycle().Id,
              CurrentStageKey__c = 'second',
              Status__c = 'Invalid'
            )
          },
          openEntries
        );
      Assert.fail('Expected DmlException');
    } catch (DmlException e) {
      Assert.isTrue(e.getMessage().contains('Status__c'), e.getMessage());
    }
    assertStored('first', 'Open', 1, 1);
  }

  @IsTest
  static void advancesTwoHundredRecords() {
    Set<Id> recordIds = accountIds(BULK_SIZE);
    newService().getOrCreate(recordIds, PROCESS_NAME);
    Map<Id, String> expectedStages = new Map<Id, String>();
    for (Id recordId : recordIds) {
      expectedStages.put(recordId, 'first');
    }

    Test.startTest();
    Map<Id, LifecycleState> states = newService()
      .advance(expectedStages, PROCESS_NAME);
    Integer queries = Limits.getQueries();
    Integer statements = Limits.getDmlStatements();
    Test.stopTest();

    Assert.areEqual(recordIds, states.keySet(), 'All must be returned');
    Assert.areEqual(5, queries, 'Queries must not grow with the batch');
    Assert.areEqual(4, statements, 'Three writes and one savepoint');
    Assert.areEqual(
      BULK_SIZE,
      [
        SELECT COUNT()
        FROM Lifecycle__c
        WHERE CurrentStageKey__c = 'second' AND OpenStagesCount__c = 1
        WITH SYSTEM_MODE
      ],
      'All must be in the next stage'
    );
  }

  @IsTest
  static void onePendingRecordBlocksTheBatch() {
    Set<Id> recordIds = accountIds(2);
    newService().getOrCreate(recordIds, PROCESS_NAME);
    Map<Id, String> expectedStages = new Map<Id, String>();
    for (Id recordId : recordIds) {
      expectedStages.put(recordId, 'first');
    }
    update as system new Account(
      Id = recordIds.iterator().next(),
      Description = null
    );
    try {
      newService().advance(expectedStages, PROCESS_NAME);
      Assert.fail('Expected LifecycleAdvanceException');
    } catch (LifecycleAdvanceException e) {
      Assert.isTrue(e.getMessage().contains('pending'), e.getMessage());
    }
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM Lifecycle__c
        WHERE CurrentStageKey__c = 'first'
        WITH SYSTEM_MODE
      ],
      'None may move'
    );
  }

  @IsTest
  static void emptyInputReturnsNothing() {
    Assert.isTrue(
      new LifecycleService()
        .advance(new Map<Id, String>(), PROCESS_NAME)
        .isEmpty(),
      'No records must return no states'
    );
  }

  @IsTest
  static void historySelectorHidesEntriesInUserMode() {
    openOne();
    Id entryId = [SELECT Id FROM LifecycleStageHistory__c WITH SYSTEM_MODE].Id;
    LifecycleStageHistorySelector selector = new LifecycleStageHistorySelector();
    Assert.areEqual(
      LifecycleStageHistory__c.SObjectType,
      selector.getSObjectType(),
      'Unexpected object type'
    );
    System.runAs(LifecycleTestFactory.createUser(false)) {
      try {
        Assert.areEqual(
          0,
          selector.selectById(new Set<Id>{ entryId }).size(),
          'User mode must hide it'
        );
      } catch (QueryException e) {
        Assert.isTrue(
          e.getMessage().contains('LifecycleStageHistory__c'),
          e.getMessage()
        );
      }
    }
  }
}
