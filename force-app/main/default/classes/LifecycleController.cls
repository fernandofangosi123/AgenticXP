/**
 * Ponto de entrada do componente de Lifecycle.
 */
public with sharing class LifecycleController {
  @TestVisible
  private static ILifecycleService service = new LifecycleService();

  /**
   * Devolve o Lifecycle do registro e o cria na primeira abertura. Um erro de configuração volta em
   * configurationError, para a página distingui-lo de uma falha inesperada.
   */
  @AuraEnabled
  public static LifecycleState openRecord(Id recordId, String processName) {
    if (recordId == null || String.isBlank(processName)) {
      throw handled('Enter the record and the process name.', null);
    }
    Savepoint beforeOpen = Database.setSavepoint();
    try {
      return service.getOrCreate(new Set<Id>{ recordId }, processName)
        .get(recordId);
    } catch (LifecycleConfigException e) {
      // Sem exceção para a página, a plataforma não desfaria sozinha um Lifecycle já inserido.
      Database.rollback(beforeOpen);
      LifecycleState state = new LifecycleState();
      state.recordId = recordId;
      state.configurationError = e.getMessage();
      return state;
    } catch (Exception e) {
      throw toHandled(
        e,
        'The Lifecycle could not be loaded. Contact your administrator.'
      );
    }
  }

  /**
   * Avança o Lifecycle para o próximo stage, ou o conclui se estiver no último. Recebe a key do stage
   * que o usuário via, para recusar o avanço se outra pessoa já tiver mudado o stage.
   */
  @AuraEnabled
  public static LifecycleState advanceStage(
    Id recordId,
    String processName,
    String expectedStageKey
  ) {
    if (
      recordId == null ||
      String.isBlank(processName) ||
      String.isBlank(expectedStageKey)
    ) {
      throw handled(
        'Enter the record, the process name and the current stage.',
        null
      );
    }
    try {
      return service.advance(
          new Map<Id, String>{ recordId => expectedStageKey },
          processName
        )
        .get(recordId);
    } catch (Exception e) {
      throw toHandled(
        e,
        'The stage could not be changed. Contact your administrator.'
      );
    }
  }

  // Só as exceções com mensagem escrita para o usuário chegam à tela; as demais usam a genérica.
  private static AuraHandledException toHandled(
    Exception cause,
    String genericMessage
  ) {
    Boolean isUserMessage =
      cause instanceof LifecycleAccessException ||
      cause instanceof LifecycleConfigException ||
      cause instanceof LifecycleAdvanceException;
    return handled(isUserMessage ? cause.getMessage() : genericMessage, cause);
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
