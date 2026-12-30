@IsTest
private class LifecycleControllerTest {
  private class ServiceStub implements ILifecycleService {
    private Exception error;

    public Map<Id, LifecycleState> getOrCreate(
      Set<Id> recordIds,
      String processName
    ) {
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
    stub.error = new LifecycleConfigException('Bad configuration');
    assertOpenFails(UserInfo.getUserId(), 'Sales', 'Bad configuration');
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
}
