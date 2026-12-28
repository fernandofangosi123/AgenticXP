/**
 * Classe base dos trigger handlers. O trigger só chama `new AccountTriggerHandler().run();`
 * e o handler sobrescreve apenas os eventos de que precisa.
 */
public abstract with sharing class TriggerHandler {
  public class TriggerHandlerException extends Exception {
  }

  public void run() {
    if (!Trigger.isExecuting) {
      throw new TriggerHandlerException(
        'TriggerHandler.run() must be called from a trigger.'
      );
    }
    dispatch(Trigger.operationType, Trigger.new, Trigger.oldMap);
  }

  @TestVisible
  private void dispatch(
    System.TriggerOperation operation,
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
    switch on operation {
      when BEFORE_INSERT {
        beforeInsert(newRecords);
      }
      when BEFORE_UPDATE {
        beforeUpdate(newRecords, oldMap);
      }
      when BEFORE_DELETE {
        beforeDelete(oldMap);
      }
      when AFTER_INSERT {
        afterInsert(newRecords);
      }
      when AFTER_UPDATE {
        afterUpdate(newRecords, oldMap);
      }
      when AFTER_DELETE {
        afterDelete(oldMap);
      }
      when AFTER_UNDELETE {
        afterUndelete(newRecords);
      }
    }
  }

  protected virtual void beforeInsert(List<SObject> newRecords) {
  }
  protected virtual void beforeUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
  }
  protected virtual void beforeDelete(Map<Id, SObject> oldMap) {
  }
  protected virtual void afterInsert(List<SObject> newRecords) {
  }
  protected virtual void afterUpdate(
    List<SObject> newRecords,
    Map<Id, SObject> oldMap
  ) {
  }
  protected virtual void afterDelete(Map<Id, SObject> oldMap) {
  }
  protected virtual void afterUndelete(List<SObject> newRecords) {
  }
}
