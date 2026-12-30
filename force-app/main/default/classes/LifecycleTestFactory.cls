/**
 * Dados compartilhados pelos testes do Lifecycle.
 */
@IsTest
public with sharing class LifecycleTestFactory {
  /**
   * Cria um usuário com o permission set LifecycleUser. Se pedido, ele também lê Account, mas, entre
   * os campos opcionais, só Description.
   */
  public static User createUser(Boolean canReadAccounts) {
    return createUser(canReadAccounts, false);
  }

  /** Igual a createUser(true), mas o usuário também edita as Accounts a que tem acesso. */
  public static User createAccountEditor() {
    return createUser(true, true);
  }

  /** Cria um usuário que pode fechar registros com o Lifecycle em aberto. */
  public static User createClosureOverrider() {
    User person = createUser(false);
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system new PermissionSetAssignment(
        AssigneeId = person.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'LifecycleClosureOverride'
          WITH SYSTEM_MODE
        ]
        .Id
      );
    }
    return person;
  }

  /** Cria um Lifecycle em aberto, no stage "first" de dois, para cada registro. */
  public static void openLifecycles(List<SObject> records) {
    List<Lifecycle__c> lifecycles = new List<Lifecycle__c>();
    for (SObject record : records) {
      lifecycles.add(
        new Lifecycle__c(
          RecordId__c = record.Id,
          ObjectApiName__c = record.getSObjectType().getDescribe().getName(),
          ProcessKey__c = 'TestProcess',
          ProcessVersion__c = 1,
          TotalStages__c = 2,
          CurrentStageKey__c = 'first',
          Status__c = 'Open'
        )
      );
    }
    new LifecycleWriter().insertWithFirstEntry(lifecycles);
  }

  private static User createUser(
    Boolean canReadAccounts,
    Boolean canEditAccounts
  ) {
    Profile minimumAccess = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Minimum Access - Salesforce'
      WITH SYSTEM_MODE
    ];
    User person = new User(
      ProfileId = minimumAccess.Id,
      LastName = 'Lifecycle',
      Alias = 'lifecyc',
      Email = 'lifecycle@example.invalid',
      Username = 'lifecycle' + System.currentTimeMillis() + '@example.invalid',
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      LanguageLocaleKey = 'en_US',
      EmailEncodingKey = 'UTF-8'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system person;
      List<Id> permissionSetIds = new List<Id>{
        [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'LifecycleUser'
          WITH SYSTEM_MODE
        ]
        .Id
      };
      if (canReadAccounts) {
        PermissionSet accountReader = new PermissionSet(
          Name = 'LifecycleTestAccountReader',
          Label = 'Lifecycle Test Account Reader'
        );
        insert as system accountReader;
        insert as system new ObjectPermissions(
          ParentId = accountReader.Id,
          SObjectType = 'Account',
          PermissionsRead = true,
          PermissionsEdit = canEditAccounts
        );
        insert as system new FieldPermissions(
          ParentId = accountReader.Id,
          SObjectType = 'Account',
          Field = 'Account.Description',
          PermissionsRead = true
        );
        permissionSetIds.add(accountReader.Id);
      }
      List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
      for (Id permissionSetId : permissionSetIds) {
        assignments.add(
          new PermissionSetAssignment(
            AssigneeId = person.Id,
            PermissionSetId = permissionSetId
          )
        );
      }
      insert as system assignments;
    }
    return person;
  }
}
