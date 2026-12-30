@IsTest
private class LifecycleControllerTest {
  private class ServiceStub implements ILifecycleService {
    private Exception error;
    private Boolean savesBeforeFailing = false;

    public Map<Id, LifecycleState> getOrCreate(
      Set<Id> recordIds,
      String processName
    ) {
      if (savesBeforeFailing) {
        insert as system new Account(Name = 'Saved before failing');
      }
      if (error != null) {
        throw error;
      }
      Map<Id, LifecycleState> states = new Map<Id, LifecycleState>();
      for (Id recordId : recordIds) {
        LifecycleState state = new LifecycleState();
        state.recordId = recordId;
        state.processName = processName;
        states.put(recordId, state);
      }
      return states;
    }

    public Map<Id, LifecycleState> advance(
      Map<Id, String> expectedStageByRecordId,
      String processName
    ) {
      Map<Id, LifecycleState> states = getOrCreate(
        expectedStageByRecordId.keySet(),
        processName
      );
      for (LifecycleState state : states.values()) {
        state.currentStageKey =
          'after ' + expectedStageByRecordId.get(state.recordId);
      }
      return states;
    }
  }

  private static void assertAdvanceFails(
    Id recordId,
    String processName,
    String stageKey,
    String expected
  ) {
    try {
      LifecycleController.advanceStage(recordId, processName, stageKey);
      Assert.fail('Expected AuraHandledException');
    } catch (AuraHandledException e) {
      Assert.areEqual(expected, e.getMessage(), 'Unexpected message');
    }
  }

  private static void assertOpenFails(
    Id recordId,
    String processName,
    String expected
  ) {
    try {
      LifecycleController.openRecord(recordId, processName);
      Assert.fail('Expected AuraHandledException');
    } catch (AuraHandledException e) {
      Assert.areEqual(expected, e.getMessage(), 'Unexpected message');
    }
  }

  @IsTest
  static void returnsTheStateOfTheRecord() {
    LifecycleController.service = new ServiceStub();
    Id recordId = UserInfo.getUserId();
    LifecycleState state = LifecycleController.openRecord(recordId, 'Sales');
    Assert.areEqual(recordId, state.recordId, 'Unexpected record');
    Assert.areEqual('Sales', state.processName, 'Unexpected process');
  }

  @IsTest
  static void missingInputIsRejected() {
    String expected = 'Enter the record and the process name.';
    assertOpenFails(null, 'Sales', expected);
    assertOpenFails(UserInfo.getUserId(), ' ', expected);
  }

  @IsTest
  static void knownErrorsKeepTheirMessage() {
    ServiceStub stub = new ServiceStub();
    LifecycleController.service = stub;
    stub.error = new LifecycleAccessException('No access');
    assertOpenFails(UserInfo.getUserId(), 'Sales', 'No access');
  }

  @IsTest
  static void configurationErrorIsReturnedInTheState() {
    ServiceStub stub = new ServiceStub();
    stub.error = new LifecycleConfigException('Bad configuration');
    LifecycleController.service = stub;
    Id recordId = UserInfo.getUserId();
    LifecycleState state = LifecycleController.openRecord(recordId, 'Sales');
    Assert.areEqual(
      'Bad configuration',
      state.configurationError,
      'Unexpected message'
    );
    Assert.areEqual(recordId, state.recordId, 'Unexpected record');
    Assert.isTrue(state.stages.isEmpty(), 'There must be no stages');
  }

  @IsTest
  static void configurationErrorUndoesWhatWasSaved() {
    ServiceStub stub = new ServiceStub();
    stub.error = new LifecycleConfigException('Bad configuration');
    stub.savesBeforeFailing = true;
    LifecycleController.service = stub;
    LifecycleController.openRecord(UserInfo.getUserId(), 'Sales');
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Account WITH SYSTEM_MODE],
      'The saved record must be rolled back'
    );
  }

  @IsTest
  static void unexpectedErrorsHideTheDetails() {
    ServiceStub stub = new ServiceStub();
    stub.error = new LifecycleException('Internal details');
    LifecycleController.service = stub;
    assertOpenFails(
      UserInfo.getUserId(),
      'Sales',
      'The Lifecycle could not be loaded. Contact your administrator.'
    );
  }

  @IsTest
  static void advanceReturnsTheNewState() {
    LifecycleController.service = new ServiceStub();
    Id recordId = UserInfo.getUserId();
    LifecycleState state = LifecycleController.advanceStage(
      recordId,
      'Sales',
      'first'
    );
    Assert.areEqual(recordId, state.recordId, 'Unexpected record');
    Assert.areEqual('after first', state.currentStageKey, 'Unexpected stage');
  }

  @IsTest
  static void advanceRejectsMissingInput() {
    String expected = 'Enter the record, the process name and the current stage.';
    assertAdvanceFails(null, 'Sales', 'first', expected);
    assertAdvanceFails(UserInfo.getUserId(), ' ', 'first', expected);
    assertAdvanceFails(UserInfo.getUserId(), 'Sales', ' ', expected);
  }

  @IsTest
  static void advanceShowsOnlyMessagesForTheUser() {
    ServiceStub stub = new ServiceStub();
    LifecycleController.service = stub;
    stub.error = new LifecycleAdvanceException('Pending fields');
    assertAdvanceFails(
      UserInfo.getUserId(),
      'Sales',
      'first',
      'Pending fields'
    );
    stub.error = new LifecycleException('Internal details');
    assertAdvanceFails(
      UserInfo.getUserId(),
      'Sales',
      'first',
      'The stage could not be changed. Contact your administrator.'
    );
  }
}
