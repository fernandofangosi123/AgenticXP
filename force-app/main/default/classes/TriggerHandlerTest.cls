@IsTest
private class TriggerHandlerTest {
  private class RecordingHandler extends TriggerHandler {
    private List<String> calls = new List<String>();

    protected override void beforeInsert(List<SObject> newRecords) {
      calls.add('beforeInsert');
    }
    protected override void beforeUpdate(
      List<SObject> newRecords,
      Map<Id, SObject> oldMap
    ) {
      calls.add('beforeUpdate');
    }
    protected override void beforeDelete(Map<Id, SObject> oldMap) {
      calls.add('beforeDelete');
    }
    protected override void afterInsert(List<SObject> newRecords) {
      calls.add('afterInsert');
    }
    protected override void afterUpdate(
      List<SObject> newRecords,
      Map<Id, SObject> oldMap
    ) {
      calls.add('afterUpdate');
    }
    protected override void afterDelete(Map<Id, SObject> oldMap) {
      calls.add('afterDelete');
    }
    protected override void afterUndelete(List<SObject> newRecords) {
      calls.add('afterUndelete');
    }
  }

  private class EmptyHandler extends TriggerHandler {
  }

  @IsTest
  static void dispatchCallsOnlyTheMatchingMethod() {
    Map<System.TriggerOperation, String> expectedCalls = new Map<System.TriggerOperation, String>{
      System.TriggerOperation.BEFORE_INSERT => 'beforeInsert',
      System.TriggerOperation.BEFORE_UPDATE => 'beforeUpdate',
      System.TriggerOperation.BEFORE_DELETE => 'beforeDelete',
      System.TriggerOperation.AFTER_INSERT => 'afterInsert',
      System.TriggerOperation.AFTER_UPDATE => 'afterUpdate',
      System.TriggerOperation.AFTER_DELETE => 'afterDelete',
      System.TriggerOperation.AFTER_UNDELETE => 'afterUndelete'
    };

    for (System.TriggerOperation operation : expectedCalls.keySet()) {
      RecordingHandler handler = new RecordingHandler();
      handler.dispatch(operation, new List<SObject>(), new Map<Id, SObject>());
      Assert.areEqual(
        new List<String>{ expectedCalls.get(operation) },
        handler.calls,
        'Unexpected calls for ' + operation
      );
    }
  }

  @IsTest
  static void eventsWithoutOverrideAreIgnored() {
    EmptyHandler handler = new EmptyHandler();
    for (System.TriggerOperation operation : System.TriggerOperation.values()) {
      handler.dispatch(operation, new List<SObject>(), new Map<Id, SObject>());
    }
    Assert.areEqual(
      0,
      Limits.getDmlStatements(),
      'Default events must do nothing'
    );
  }

  @IsTest
  static void runOutsideTriggerThrows() {
    try {
      new EmptyHandler().run();
      Assert.fail('Expected TriggerHandlerException');
    } catch (TriggerHandler.TriggerHandlerException e) {
      Assert.isTrue(
        e.getMessage().contains('must be called from a trigger'),
        'Unexpected message: ' + e.getMessage()
      );
    }
  }
}
