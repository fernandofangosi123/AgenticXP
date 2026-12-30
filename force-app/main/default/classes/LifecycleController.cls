/**
 * Ponto de entrada do componente de Lifecycle.
 */
public with sharing class LifecycleController {
  @TestVisible
  private static ILifecycleService service = new LifecycleService();

  /** Devolve o Lifecycle do registro e o cria na primeira abertura. */
  @AuraEnabled
  public static LifecycleState openRecord(Id recordId, String processName) {
    if (recordId == null || String.isBlank(processName)) {
      throw handled('Enter the record and the process name.', null);
    }
    try {
      return service.getOrCreate(new Set<Id>{ recordId }, processName)
        .get(recordId);
    } catch (LifecycleAccessException e) {
      throw handled(e.getMessage(), e);
    } catch (LifecycleConfigException e) {
      throw handled(e.getMessage(), e);
    } catch (Exception e) {
      throw handled(
        'The Lifecycle could not be loaded. Contact your administrator.',
        e
      );
    }
  }

  private static AuraHandledException handled(String message, Exception cause) {
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message);
    if (cause != null) {
      error.initCause(cause);
    }
    return error;
  }
}
