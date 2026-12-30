@IsTest
private with sharing class LifecyclePendingServiceTest {
  private static LifecycleProcessConfig.Stage stageOf(
    Map<String, Boolean> requiredByField
  ) {
    LifecycleProcessConfig.Stage stage = new LifecycleProcessConfig.Stage();
    stage.key = 'first';
    stage.fields = new List<LifecycleProcessConfig.StageField>();
    for (String fieldName : requiredByField.keySet()) {
      LifecycleProcessConfig.StageField field = new LifecycleProcessConfig.StageField();
      field.apiName = fieldName;
      field.required = requiredByField.get(fieldName);
      stage.fields.add(field);
    }
    return stage;
  }

  private static LifecyclePending evaluateOne(
    SObject record,
    Map<String, Boolean> requiredByField
  ) {
    return new LifecyclePendingService()
      .evaluate(
        new Map<Id, LifecycleProcessConfig.Stage>{
          record.Id => stageOf(requiredByField)
        },
        record.getSObjectType()
      )
      .get(record.Id);
  }

  @IsTest
  static void emptyValuesArePending() {
    for (Object value : new List<Object>{ null, '', '   ', false }) {
      Assert.isTrue(
        LifecyclePendingService.isPending(value),
        'Must be pending: "' + value + '"'
      );
    }
  }

  @IsTest
  static void filledValuesAreNotPending() {
    for (
      Object value : new List<Object>{ 0, 0.0, 'text', true, Date.today() }
    ) {
      Assert.isFalse(
        LifecyclePendingService.isPending(value),
        'Must be filled: "' + value + '"'
      );
    }
  }

  @IsTest
  static void onlyRequiredEmptyFieldsAreReturnedInStageOrder() {
    Account record = new Account(Name = 'Pending', NumberOfEmployees = 0);
    insert as system record;

    LifecyclePending pending = evaluateOne(
      record,
      new Map<String, Boolean>{
        'phone' => true,
        'NumberOfEmployees' => true,
        'Website' => false,
        'Description' => true
      }
    );

    Assert.areEqual(2, pending.fields.size(), 'Unexpected pending fields');
    Assert.areEqual('Phone', pending.fields[0].apiName, 'Unexpected first');
    Assert.areEqual(
      Schema.SObjectType.Account.fields.Phone.getLabel(),
      pending.fields[0].label,
      'Unexpected label'
    );
    Assert.areEqual('Description', pending.fields[1].apiName, 'Wrong order');
    Assert.isNull(pending.hiddenFieldWarning, 'Every field is visible');
    Assert.isTrue(pending.hasAny(), 'There are pending fields');
  }

  @IsTest
  static void checkboxMustBeChecked() {
    Contact record = new Contact(LastName = 'Pending', DoNotCall = false);
    insert as system record;
    Map<String, Boolean> required = new Map<String, Boolean>{
      'DoNotCall' => true
    };
    Assert.isTrue(evaluateOne(record, required).hasAny(), 'Unchecked');

    record.DoNotCall = true;
    update as system record;
    Assert.isFalse(evaluateOne(record, required).hasAny(), 'Checked');
  }

  @IsTest
  static void hiddenFieldOnlyGivesGenericWarning() {
    User reader = LifecycleTestFactory.createUser(true);
    Account record = new Account(Name = 'Pending', OwnerId = reader.Id);
    Account complete = new Account(
      Name = 'Complete',
      OwnerId = reader.Id,
      Phone = '5550100',
      Description = 'Filled'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system new List<Account>{ record, complete };
    }
    Map<String, Boolean> required = new Map<String, Boolean>{
      'Phone' => true,
      'Description' => true
    };

    System.runAs(reader) {
      LifecyclePending pending = evaluateOne(record, required);
      Assert.areEqual(1, pending.fields.size(), 'Only the visible field');
      Assert.areEqual('Description', pending.fields[0].apiName, 'Wrong field');
      Assert.isNotNull(pending.hiddenFieldWarning, 'Must warn about the other');
      Assert.isFalse(
        JSON.serialize(pending).containsIgnoreCase('phone'),
        'Hidden field must not be revealed'
      );

      Assert.isTrue(
        evaluateOne(record, new Map<String, Boolean>{ 'Phone' => true })
          .hasAny(),
        'A hidden field alone is still pending'
      );
      Assert.isFalse(
        evaluateOne(complete, required).hasAny(),
        'A filled hidden field must not warn'
      );
    }
  }

  @IsTest
  static void stageWithoutRequiredFieldsNeedsNoQuery() {
    Account record = new Account(Name = 'Pending');
    insert as system record;
    Integer queriesBefore = Limits.getQueries();
    LifecyclePending pending = evaluateOne(
      record,
      new Map<String, Boolean>{ 'Phone' => false }
    );
    Assert.isFalse(pending.hasAny(), 'Nothing is required');
    Assert.areEqual(queriesBefore, Limits.getQueries(), 'No query is needed');
  }

  @IsTest
  static void evaluatesTwoHundredRecords() {
    List<Account> accounts = new List<Account>();
    for (Integer i = 0; i < 200; i++) {
      accounts.add(
        new Account(
          Name = 'Pending ' + i,
          Phone = Math.mod(i, 2) == 0 ? '5550100' : null
        )
      );
    }
    insert as system accounts;
    Map<Id, LifecycleProcessConfig.Stage> stages = new Map<Id, LifecycleProcessConfig.Stage>();
    for (Account record : accounts) {
      stages.put(
        record.Id,
        stageOf(new Map<String, Boolean>{ 'Phone' => true })
      );
    }

    Test.startTest();
    Map<Id, LifecyclePending> results = new LifecyclePendingService()
      .evaluate(stages, Account.SObjectType);
    Integer queries = Limits.getQueries();
    Test.stopTest();

    Assert.areEqual(1, queries, 'One query for the whole batch');
    Assert.areEqual(200, results.size(), 'Every record must be returned');
    for (Account record : accounts) {
      Assert.areEqual(
        record.Phone == null,
        results.get(record.Id).hasAny(),
        'Unexpected result for ' + record.Name
      );
    }
  }
}
