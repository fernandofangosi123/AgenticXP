@IsTest
private with sharing class LifecycleServiceTest {
  // Test data and checks use system mode; the runAs tests exercise the user's real permissions.
  private static final String PROCESS_NAME = 'Sales';
  private static final Integer BULK_SIZE = 200;

  /** Stands in for the Custom Metadata, which tests cannot insert. */
  private class ProcessStub implements ILifecycleProcessService {
    private Integer activeVersion = 1;
    private Boolean hasError = false;
    private String extraField = '';

    public LifecycleProcessConfig getActiveVersion(
      String processName,
      Schema.SObjectType objectType
    ) {
      if (hasError) {
        throw new LifecycleConfigException('No active version');
      }
      return getVersion(processName, activeVersion, objectType);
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

    public LifecycleProcessConfig getVersion(
      String processName,
      Integer version,
      Schema.SObjectType objectType
    ) {
      LifecycleProcessConfig config = (LifecycleProcessConfig) JSON.deserialize(
        '{"stages":[{"key":"first","fields":[{"apiName":"Description","required":true}' +
          extraField +
          ']},{"key":"second","fields":[]}]}',
        LifecycleProcessConfig.class
      );
      config.processName = processName;
      config.version = version;
      return config;
    }
  }

  /** Misses the Lifecycle on the first query, as when another user creates it right after. */
  private class RaceSelectorStub implements ILifecycleSelector {
    private Integer calls = 0;

    public List<Lifecycle__c> selectByRecordIds(Set<Id> recordIds) {
      calls++;
      return calls == 1
        ? new List<Lifecycle__c>()
        : new LifecycleSelector().selectByRecordIds(recordIds);
    }

    public List<Lifecycle__c> selectByRecordIdsForUpdate(Set<Id> recordIds) {
      return new LifecycleSelector().selectByRecordIdsForUpdate(recordIds);
    }
  }

  @TestSetup
  static void createAccounts() {
    List<Account> accounts = new List<Account>();
    for (Integer i = 0; i < BULK_SIZE; i++) {
      accounts.add(new Account(Name = 'Lifecycle ' + i));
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

  private static ILifecycleService serviceWith(ProcessStub process) {
    return new LifecycleService(
      new LifecycleSelector(),
      process,
      new LifecyclePendingService()
    );
  }

  private static LifecycleState openOne(Id recordId, ProcessStub process) {
    return serviceWith(process)
      .getOrCreate(new Set<Id>{ recordId }, PROCESS_NAME)
      .get(recordId);
  }

  private static void assertCounts(Integer expected, String message) {
    Assert.areEqual(
      expected,
      [SELECT COUNT() FROM Lifecycle__c WITH SYSTEM_MODE],
      message + ': Lifecycles'
    );
    Assert.areEqual(
      expected,
      [SELECT COUNT() FROM LifecycleStageHistory__c WITH SYSTEM_MODE],
      message + ': history entries'
    );
  }

  private static void assertClosedIsNotCreated(SObject record) {
    insert as system record;
    LifecycleState state = openOne(record.Id, new ProcessStub());
    Assert.isTrue(state.isClosedWithoutLifecycle, 'Must report the closed one');
    Assert.isNull(state.lifecycleId, 'Closed record must have no Lifecycle');
    Assert.isTrue(state.stages.isEmpty(), 'Closed record must have no stages');
    assertCounts(0, 'Closed record must create nothing');
  }

  @IsTest
  static void firstOpeningCreatesLifecycleAndHistory() {
    Id recordId = accountIds(1).iterator().next();

    Test.startTest();
    LifecycleState state = openOne(recordId, new ProcessStub());
    Test.stopTest();

    Assert.areEqual(recordId, state.recordId, 'Unexpected record');
    Assert.areEqual(PROCESS_NAME, state.processName, 'Unexpected process');
    Assert.areEqual(1, state.version, 'Expected the active version');
    Assert.areEqual(2, state.totalStages, 'Unexpected total');
    Assert.areEqual('first', state.currentStageKey, 'Expected first stage');
    Assert.areEqual('Open', state.status, 'Must start as Open');
    Assert.isNull(state.warning, 'Same process must not warn');
    LifecycleStageHistory__c entry = [
      SELECT Lifecycle__c, StageKey__c, EnteredBy__c, EnteredAt__c, ExitedAt__c
      FROM LifecycleStageHistory__c
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(state.lifecycleId, entry.Lifecycle__c, 'Wrong parent');
    Assert.areEqual('first', entry.StageKey__c, 'Wrong stage');
    Assert.areEqual(UserInfo.getUserId(), entry.EnteredBy__c, 'Wrong user');
    Assert.isNotNull(entry.EnteredAt__c, 'Entry time is required');
    Assert.isNull(entry.ExitedAt__c, 'First entry must be open');
  }

  @IsTest
  static void openLifecycleReturnsPendingFields() {
    Id recordId = accountIds(1).iterator().next();
    LifecycleState state = openOne(recordId, new ProcessStub());
    Assert.areEqual(1, state.pending.fields.size(), 'Description is missing');
    Assert.areEqual(
      'Description',
      state.pending.fields[0].apiName,
      'Unexpected field'
    );

    update as system new Account(Id = recordId, Description = 'Filled');
    state = openOne(recordId, new ProcessStub());
    Assert.isFalse(state.pending.hasAny(), 'Filled field is not pending');
  }

  @IsTest
  static void stagesAreReturnedInOrder() {
    LifecycleState state = openOne(
      accountIds(1).iterator().next(),
      new ProcessStub()
    );
    Assert.areEqual(2, state.stages.size(), 'Unexpected number of stages');
    Assert.areEqual('first', state.stages[0].key, 'Unexpected first stage');
    Assert.areEqual('second', state.stages[1].key, 'Unexpected second stage');
    Assert.areEqual(
      'Description',
      state.stages[0].fields[0].apiName,
      'Unexpected field'
    );
    Assert.isTrue(state.stages[0].fields[0].required, 'Must be required');
  }

  @IsTest
  static void stagesOmitFieldsTheUserCannotRead() {
    User reader = LifecycleTestFactory.createUser(true);
    Id recordId = accountIds(1).iterator().next();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update as system new Account(Id = recordId, OwnerId = reader.Id);
    }
    ProcessStub process = new ProcessStub();
    process.extraField = ',{"apiName":"Industry","required":true}';

    LifecycleState state;
    System.runAs(reader) {
      state = openOne(recordId, process);
    }

    Assert.areEqual(
      1,
      state.stages[0].fields.size(),
      'Industry must be left out'
    );
    Assert.areEqual(
      'Description',
      state.stages[0].fields[0].apiName,
      'Only the readable field must be returned'
    );
    Assert.areEqual(2, state.pending.total, 'Hidden fields count as pending');
  }

  @IsTest
  static void finishedLifecycleHasNoPendingFields() {
    for (String status : new List<String>{ 'Completed', 'Cancelled' }) {
      Id recordId = new List<Id>(accountIds(2))[status == 'Completed' ? 0 : 1];
      LifecycleState state = openOne(recordId, new ProcessStub());
      update as system new Lifecycle__c(
        Id = state.lifecycleId,
        Status__c = status
      );
      state = openOne(recordId, new ProcessStub());
      Assert.areEqual(status, state.status, 'Unexpected status');
      Assert.isNull(state.pending, status + ' must not be evaluated');
      Assert.areEqual(2, state.stages.size(), status + ' must keep the stages');
    }
  }

  @IsTest
  static void stageMissingFromConfigurationFails() {
    Id recordId = accountIds(1).iterator().next();
    LifecycleState state = openOne(recordId, new ProcessStub());
    update as system new Lifecycle__c(
      Id = state.lifecycleId,
      CurrentStageKey__c = 'removed'
    );
    try {
      openOne(recordId, new ProcessStub());
      Assert.fail('Expected LifecycleConfigException');
    } catch (LifecycleConfigException e) {
      Assert.isTrue(e.getMessage().contains('"removed"'), e.getMessage());
    }
  }

  @IsTest
  static void nextOpeningKeepsOriginalVersion() {
    Id recordId = accountIds(1).iterator().next();
    ProcessStub process = new ProcessStub();
    LifecycleState first = openOne(recordId, process);
    process.activeVersion = 2;

    LifecycleState second = openOne(recordId, process);

    Assert.areEqual(first.lifecycleId, second.lifecycleId, 'Must be the same');
    Assert.areEqual(1, second.version, 'Must keep the original version');
    assertCounts(1, 'Reopening must create nothing');
  }

  @IsTest
  static void simultaneousOpeningReturnsTheExistingOne() {
    Id recordId = accountIds(1).iterator().next();
    LifecycleState winner = openOne(recordId, new ProcessStub());

    LifecycleState loser = new LifecycleService(
        new RaceSelectorStub(),
        new ProcessStub(),
        new LifecyclePendingService()
      )
      .getOrCreate(new Set<Id>{ recordId }, PROCESS_NAME)
      .get(recordId);

    Assert.areEqual(winner.lifecycleId, loser.lifecycleId, 'Must be the same');
    assertCounts(1, 'The race must leave only one');
  }

  @IsTest
  static void readOnlyUsersCreateAndShareTheLifecycle() {
    User reader = LifecycleTestFactory.createUser(true);
    Id recordId = accountIds(1).iterator().next();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update as system new Account(Id = recordId, OwnerId = reader.Id);
    }

    LifecycleState created;
    System.runAs(reader) {
      Assert.isFalse(
        Schema.SObjectType.Account.isUpdateable(),
        'User must be read only'
      );
      created = openOne(recordId, new ProcessStub());
    }
    LifecycleState seenByOther = openOne(recordId, new ProcessStub());

    Assert.isNotNull(created.lifecycleId, 'Reader must create it');
    Assert.isFalse(created.canEdit, 'Reader must not edit');
    Assert.isTrue(seenByOther.canEdit, 'The other user must edit');
    Assert.areEqual(created.lifecycleId, seenByOther.lifecycleId, 'Must match');
    assertCounts(1, 'Both users must use the same one');
  }

  @IsTest
  static void ownerWithEditPermissionCanEdit() {
    User editor = LifecycleTestFactory.createAccountEditor();
    Id recordId = accountIds(1).iterator().next();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update as system new Account(Id = recordId, OwnerId = editor.Id);
    }
    System.runAs(editor) {
      Assert.isTrue(
        openOne(recordId, new ProcessStub()).canEdit,
        'Owner must edit'
      );
    }
  }

  @IsTest
  static void userWithoutReadAccessCreatesNothing() {
    User stranger = LifecycleTestFactory.createUser(false);
    Id recordId = accountIds(1).iterator().next();

    System.runAs(stranger) {
      try {
        openOne(recordId, new ProcessStub());
        Assert.fail('Expected LifecycleAccessException');
      } catch (LifecycleAccessException e) {
        Assert.isTrue(e.getMessage().contains('access'), e.getMessage());
      }
    }
    assertCounts(0, 'Denied access must create nothing');
  }

  @IsTest
  static void deletedRecordInBatchCreatesNothing() {
    Set<Id> recordIds = accountIds(2);
    delete as system new Account(Id = recordIds.iterator().next());

    try {
      serviceWith(new ProcessStub()).getOrCreate(recordIds, PROCESS_NAME);
      Assert.fail('Expected LifecycleAccessException');
    } catch (LifecycleAccessException e) {
      Assert.isTrue(e.getMessage().contains('does not exist'), e.getMessage());
    }
    assertCounts(0, 'One unreadable record must block the batch');
  }

  @IsTest
  static void closedCaseIsNotCreated() {
    CaseStatus closed = [
      SELECT ApiName
      FROM CaseStatus
      WHERE IsClosed = TRUE
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    assertClosedIsNotCreated(new Case(Status = closed.ApiName));
  }

  @IsTest
  static void closedOpportunityIsNotCreated() {
    OpportunityStage closed = [
      SELECT ApiName
      FROM OpportunityStage
      WHERE IsClosed = TRUE AND IsActive = TRUE
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    assertClosedIsNotCreated(
      new Opportunity(
        Name = 'Closed',
        StageName = closed.ApiName,
        CloseDate = Date.today()
      )
    );
  }

  @IsTest
  static void closedCaseKeepsExistingLifecycle() {
    Case record = new Case();
    insert as system record;
    LifecycleState beforeClosing = openOne(record.Id, new ProcessStub());
    // An open Lifecycle would block the closure.
    update as system new Lifecycle__c(
      Id = beforeClosing.lifecycleId,
      Status__c = 'Completed'
    );
    record.Status = [
      SELECT ApiName
      FROM CaseStatus
      WHERE IsClosed = TRUE
      WITH SYSTEM_MODE
      LIMIT 1
    ]
    .ApiName;
    update as system record;

    LifecycleState afterClosing = openOne(record.Id, new ProcessStub());

    Assert.areEqual(
      beforeClosing.lifecycleId,
      afterClosing.lifecycleId,
      'Closing must not hide the Lifecycle'
    );
    Assert.isFalse(afterClosing.isClosedWithoutLifecycle, 'It has a Lifecycle');
  }

  @IsTest
  static void differentProcessWarnsAndKeepsTheStoredOne() {
    Id recordId = accountIds(1).iterator().next();
    openOne(recordId, new ProcessStub());

    LifecycleState state = serviceWith(new ProcessStub())
      .getOrCreate(new Set<Id>{ recordId }, 'Support')
      .get(recordId);

    Assert.areEqual(
      PROCESS_NAME,
      state.processName,
      'Must keep the stored process'
    );
    Assert.isTrue(
      state.warning.contains('Support') && state.warning.contains(PROCESS_NAME),
      'Warning must name both: ' + state.warning
    );
    assertCounts(1, 'Another process must create nothing');
  }

  @IsTest
  static void configurationErrorCreatesNothing() {
    ProcessStub process = new ProcessStub();
    process.hasError = true;
    try {
      openOne(accountIds(1).iterator().next(), process);
      Assert.fail('Expected LifecycleConfigException');
    } catch (LifecycleConfigException e) {
      Assert.areEqual('No active version', e.getMessage(), 'Wrong error');
    }
    assertCounts(0, 'Invalid configuration must create nothing');
  }

  @IsTest
  static void mixedObjectsAreRejected() {
    Set<Id> recordIds = accountIds(1);
    recordIds.add(UserInfo.getUserId());
    try {
      serviceWith(new ProcessStub()).getOrCreate(recordIds, PROCESS_NAME);
      Assert.fail('Expected LifecycleException');
    } catch (LifecycleException e) {
      Assert.isTrue(e.getMessage().contains('same object'), e.getMessage());
    }
  }

  @IsTest
  static void failedInsertRollsBackEverything() {
    List<Lifecycle__c> lifecycles = new List<Lifecycle__c>();
    for (Id recordId : accountIds(2)) {
      lifecycles.add(
        new Lifecycle__c(
          RecordId__c = recordId,
          ObjectApiName__c = 'Account',
          ProcessKey__c = PROCESS_NAME,
          ProcessVersion__c = 1,
          TotalStages__c = lifecycles.size(), // 0 is rejected by PositiveStageCount
          CurrentStageKey__c = 'first',
          Status__c = 'Open'
        )
      );
    }
    try {
      new LifecycleWriter().insertWithFirstEntry(lifecycles);
      Assert.fail('Expected LifecycleException');
    } catch (LifecycleException e) {
      Assert.isTrue(
        e.getMessage().contains('Total stages'),
        'Unexpected message: ' + e.getMessage()
      );
    }
    assertCounts(0, 'The valid row must be rolled back too');
  }

  @IsTest
  static void opensTwoHundredRecords() {
    Set<Id> recordIds = accountIds(BULK_SIZE);
    LifecycleState existing = openOne(
      recordIds.iterator().next(),
      new ProcessStub()
    );

    Test.startTest();
    Map<Id, LifecycleState> states = serviceWith(new ProcessStub())
      .getOrCreate(recordIds, PROCESS_NAME);
    Integer queries = Limits.getQueries();
    Test.stopTest();

    Assert.areEqual(
      recordIds,
      states.keySet(),
      'Every record must be returned'
    );
    Assert.areEqual(
      existing.lifecycleId,
      states.get(existing.recordId).lifecycleId,
      'Existing Lifecycle must be kept'
    );
    Assert.areEqual(5, queries, 'Queries must not grow with the batch');
    for (LifecycleState state : states.values()) {
      Assert.isTrue(state.canEdit, 'Every record must be editable');
    }
    assertCounts(BULK_SIZE, 'One per record');
  }

  @IsTest
  static void emptyInputReturnsNothing() {
    Assert.isTrue(
      new LifecycleService().getOrCreate(new Set<Id>(), PROCESS_NAME).isEmpty(),
      'No records must return no states'
    );
  }

  @IsTest
  static void selectorReturnsLifecyclesById() {
    LifecycleState state = openOne(
      accountIds(1).iterator().next(),
      new ProcessStub()
    );
    LifecycleSelector selector = new LifecycleSelector();
    Assert.areEqual(
      Lifecycle__c.SObjectType,
      selector.getSObjectType(),
      'Unexpected object type'
    );
    System.runAs(LifecycleTestFactory.createUser(false)) {
      Assert.areEqual(
        0,
        countReadable(selector, state.lifecycleId),
        'User mode must hide it'
      );
    }
  }

  // A user without the LifecycleRead permission set cannot query the object at all.
  private static Integer countReadable(
    LifecycleSelector selector,
    Id recordId
  ) {
    try {
      return selector.selectById(new Set<Id>{ recordId }).size();
    } catch (QueryException e) {
      Assert.isTrue(e.getMessage().contains('Lifecycle__c'), e.getMessage());
      return 0;
    }
  }

  @IsTest
  static void sourceSelectorKeepsItsObjectType() {
    Assert.areEqual(
      Account.SObjectType,
      new SourceRecordSelector(Account.SObjectType).getSObjectType(),
      'Unexpected object type'
    );
  }
}
