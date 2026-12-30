@IsTest
private class LifecycleProcessServiceTest {
  private static final String PROCESS = 'Sales';
  private static final String VALID_JSON = '{"stages":[{"key":"b","label":"B","icon":"standard:lead","blockOnPending":false,"fields":[{"apiName":"Amount","required":true},{"apiName":"nextstep"}]},{"key":"a","label":"A"}]}';

  private class SelectorStub implements ILifecycleProcessSelector {
    private List<LifecycleProcess__mdt> records;

    private SelectorStub(List<LifecycleProcess__mdt> records) {
      this.records = records;
    }

    public List<LifecycleProcess__mdt> selectByProcess(String processName) {
      return records;
    }

    public List<LifecycleProcess__mdt> selectByProcesses(
      Set<String> processNames
    ) {
      return records;
    }
  }

  private static LifecycleProcess__mdt version(
    Integer versionNumber,
    Boolean isActive,
    String configuration
  ) {
    return new LifecycleProcess__mdt(
      DeveloperName = 'Sales_v' + versionNumber,
      Process__c = PROCESS,
      Version__c = versionNumber,
      IsActive__c = isActive,
      Configuration__c = configuration
    );
  }

  private static ILifecycleProcessService serviceWith(
    List<LifecycleProcess__mdt> records
  ) {
    return new LifecycleProcessService(new SelectorStub(records));
  }

  private static void assertActiveFails(
    List<LifecycleProcess__mdt> records,
    List<String> expectedParts
  ) {
    String message;
    try {
      serviceWith(records).getActiveVersion(PROCESS, Opportunity.SObjectType);
    } catch (LifecycleConfigException e) {
      message = e.getMessage();
    }
    Assert.isNotNull(message, 'Expected an error with: ' + expectedParts);
    for (String part : expectedParts) {
      Assert.isTrue(
        message.contains(part),
        'Missing "' + part + '": ' + message
      );
    }
  }

  private static void assertJsonFails(
    String configuration,
    List<String> expectedParts
  ) {
    assertActiveFails(
      new List<LifecycleProcess__mdt>{ version(1, true, configuration) },
      expectedParts
    );
  }

  @IsTest
  static void activeVersionKeepsOrderAndAppliesDefaults() {
    LifecycleProcessConfig config = serviceWith(
        new List<LifecycleProcess__mdt>{
          version(1, false, 'invalid but inactive'),
          version(2, true, VALID_JSON)
        }
      )
      .getActiveVersion(PROCESS, Opportunity.SObjectType);

    Assert.areEqual(PROCESS, config.processName, 'Unexpected process');
    Assert.areEqual(2, config.version, 'Expected the active version');
    Assert.areEqual('b', config.stages[0].key, 'List order must be kept');
    Assert.areEqual('a', config.stages[1].key, 'List order must be kept');
    Assert.isFalse(config.stages[0].blockOnPending, 'Explicit false is kept');
    Assert.isTrue(config.stages[1].blockOnPending, 'Default must be true');
    Assert.isTrue(config.stages[0].fields[0].required, 'Required is kept');
    Assert.isFalse(config.stages[0].fields[1].required, 'Default is false');
    Assert.areEqual(0, config.stages[1].fields.size(), 'Default is empty');
  }

  @IsTest
  static void specificVersionMayBeInactive() {
    LifecycleProcessConfig config = serviceWith(
        new List<LifecycleProcess__mdt>{
          version(1, false, VALID_JSON),
          version(2, true, VALID_JSON)
        }
      )
      .getVersion(PROCESS, 1, Opportunity.SObjectType);
    Assert.areEqual(1, config.version, 'Expected the requested version');
  }

  @IsTest
  static void severalVersionsAreReturnedIgnoringCase() {
    Map<String, LifecycleProcessConfig> configs = serviceWith(
        new List<LifecycleProcess__mdt>{
          version(1, false, VALID_JSON),
          version(2, true, VALID_JSON),
          version(3, false, 'invalid but not requested')
        }
      )
      .getVersions(
        new Map<String, Set<Integer>>{ 'SALES' => new Set<Integer>{ 1, 2 } },
        Opportunity.SObjectType
      );
    Assert.areEqual(2, configs.size(), 'Only the requested versions');
    for (Integer versionNumber : new List<Integer>{ 1, 2 }) {
      Assert.areEqual(
        versionNumber,
        configs.get(LifecycleProcessConfig.keyOf(PROCESS, versionNumber))
          .version,
        'Unexpected version'
      );
    }
  }

  @IsTest
  static void missingOrDuplicatedSpecificVersionFails() {
    ILifecycleProcessService service = serviceWith(
      new List<LifecycleProcess__mdt>{
        version(1, true, VALID_JSON),
        version(1, false, VALID_JSON)
      }
    );
    Map<Integer, String> expectedByVersion = new Map<Integer, String>{
      1 => 'more than one record with version 1',
      9 => 'Version 9 of process "Sales" does not exist'
    };
    for (Integer versionNumber : expectedByVersion.keySet()) {
      try {
        service.getVersion(PROCESS, versionNumber, Opportunity.SObjectType);
        Assert.fail('Expected LifecycleConfigException');
      } catch (LifecycleConfigException e) {
        Assert.isTrue(
          e.getMessage().contains(expectedByVersion.get(versionNumber)),
          'Unexpected message: ' + e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void noActiveVersionFails() {
    assertActiveFails(
      new List<LifecycleProcess__mdt>{ version(1, false, VALID_JSON) },
      new List<String>{ 'has no active version' }
    );
  }

  @IsTest
  static void moreThanOneActiveVersionFails() {
    assertActiveFails(
      new List<LifecycleProcess__mdt>{
        version(1, true, VALID_JSON),
        version(2, true, VALID_JSON)
      },
      new List<String>{ 'more than one active version', 'Sales_v1, Sales_v2' }
    );
  }

  @IsTest
  static void invalidJsonFails() {
    assertJsonFails(null, new List<String>{ 'is empty' });
    assertJsonFails('{"stages":', new List<String>{ 'JSON is invalid' });
    assertJsonFails('{"stages":[null]}', new List<String>{ 'JSON is invalid' });
    assertJsonFails('[]', new List<String>{ 'JSON is invalid' });
    assertJsonFails(
      '{"stages":[{"key":"a","blockOnPending":"maybe"}]}',
      new List<String>{ 'JSON is invalid' }
    );
  }

  @IsTest
  static void missingStagesFail() {
    for (
      String configuration : new List<String>{ 'null', '{}', '{"stages":[]}' }
    ) {
      assertJsonFails(configuration, new List<String>{ 'no stage is defined' });
    }
  }

  @IsTest
  static void allStageErrorsAreReportedTogether() {
    assertJsonFails(
      '{"stages":[{"key":"a","fields":[{"apiName":"Account.Name"},{"apiName":"Nope__c"},{}]},{"key":"a"},{"label":"C"}]}',
      new List<String>{
        'Process "Sales", version 1',
        '"Account.Name" in stage "a" is a relationship field',
        '"Nope__c" in stage "a" does not exist on object Opportunity',
        'without "apiName" in stage "a"',
        'The key "a" is repeated',
        'position 3 has no "key"'
      }
    );
  }

  @IsTest
  static void handlesTwoHundredStages() {
    List<Object> stages = new List<Object>();
    for (Integer i = 0; i < 200; i++) {
      stages.add(new Map<String, Object>{ 'key' => 'stage' + i });
    }
    LifecycleProcessConfig config = serviceWith(
        new List<LifecycleProcess__mdt>{
          version(
            1,
            true,
            JSON.serialize(new Map<String, Object>{ 'stages' => stages })
          )
        }
      )
      .getActiveVersion(PROCESS, Opportunity.SObjectType);
    Assert.areEqual(200, config.stages.size(), 'Every stage must be returned');
    Assert.areEqual('stage199', config.stages[199].key, 'Order must be kept');
  }
}
