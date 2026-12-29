@IsTest
private class LifecycleProcessSelectorTest {
  private static User createUser() {
    Profile minimumAccess = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Minimum Access - Salesforce'
    ];
    String username = 'lifecycle' + System.currentTimeMillis() + '@example.com';
    User testUser = new User(
      ProfileId = minimumAccess.Id,
      LastName = 'Lifecycle',
      Alias = 'lifecyc',
      Email = 'lifecycle@example.com',
      Username = username,
      TimeZoneSidKey = 'GMT',
      LocaleSidKey = 'en_US',
      LanguageLocaleKey = 'en_US',
      EmailEncodingKey = 'UTF-8'
    );
    insert as system testUser;
    return testUser;
  }

  @IsTest
  static void userWithPermissionSetCanQuery() {
    User reader = createUser();
    PermissionSet configReader = [
      SELECT Id
      FROM PermissionSet
      WHERE Name = 'Lifecycle_Config_Reader'
    ];
    insert as system new PermissionSetAssignment(
      AssigneeId = reader.Id,
      PermissionSetId = configReader.Id
    );

    System.runAs(reader) {
      LifecycleProcessSelector selector = new LifecycleProcessSelector();
      Assert.areEqual(
        0,
        selector.selectByProcess('process that does not exist').size(),
        'Unknown process must return no versions'
      );
      Assert.areEqual(
        0,
        selector.selectById(new Set<Id>()).size(),
        'No IDs must return no versions'
      );
    }
  }

  @IsTest
  static void userWithoutPermissionSetCannotQuery() {
    System.runAs(createUser()) {
      try {
        new LifecycleProcessSelector().selectByProcess('any');
        Assert.fail('Expected QueryException');
      } catch (QueryException e) {
        Assert.isTrue(
          e.getMessage().contains('Lifecycle_Process__mdt'),
          'Unexpected message: ' + e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void returnsItsObjectType() {
    Assert.areEqual(
      Lifecycle_Process__mdt.SObjectType,
      new LifecycleProcessSelector().getSObjectType(),
      'Unexpected object type'
    );
  }
}
