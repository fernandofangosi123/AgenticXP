/**
 * Grava os Lifecycles junto com as passagens do histórico.
 *
 * Usa without sharing e system mode porque os usuários comuns não editam esses objetos, e o Lifecycle
 * pertence a quem abriu o registro primeiro. Quem chama deve conferir antes o acesso ao registro de
 * origem: leitura para criar e edição para avançar ou cancelar.
 */
public without sharing class LifecycleWriter {
  private static final String STATUS_OPEN = 'Open';

  /**
   * Insere os Lifecycles. Ignora os registros que já ganharam um Lifecycle em outra transação: eles
   * ficam sem ID. Qualquer outro erro desfaz toda a gravação.
   */
  public void insertWithFirstEntry(List<Lifecycle__c> lifecycles) {
    Savepoint beforeInsert = Database.setSavepoint();
    try {
      List<LifecycleStageHistory__c> entries = new List<LifecycleStageHistory__c>();
      List<Database.SaveResult> results = Database.insert(
        lifecycles,
        false,
        AccessLevel.SYSTEM_MODE
      );
      for (Integer i = 0; i < results.size(); i++) {
        if (results[i].isSuccess()) {
          entries.add(
            newEntry(
              results[i].getId(),
              lifecycles[i].CurrentStageKey__c,
              System.now()
            )
          );
        } else {
          requireDuplicate(results[i]);
        }
      }
      insert as system entries;
    } catch (Exception e) {
      Database.rollback(beforeInsert);
      throw e;
    }
  }

  /**
   * Fecha as passagens abertas e grava o novo stage ou a nova situação dos Lifecycles. Os que continuam
   * em aberto ganham a passagem do novo stage. Qualquer erro desfaz toda a gravação.
   */
  public void saveTransition(
    List<Lifecycle__c> lifecycles,
    List<LifecycleStageHistory__c> openEntries
  ) {
    Datetime movedAt = System.now();
    List<LifecycleStageHistory__c> closedEntries = new List<LifecycleStageHistory__c>();
    for (LifecycleStageHistory__c entry : openEntries) {
      closedEntries.add(
        new LifecycleStageHistory__c(Id = entry.Id, ExitedAt__c = movedAt)
      );
    }
    List<LifecycleStageHistory__c> nextEntries = new List<LifecycleStageHistory__c>();
    for (Lifecycle__c lifecycle : lifecycles) {
      if (lifecycle.Status__c == STATUS_OPEN) {
        nextEntries.add(
          newEntry(lifecycle.Id, lifecycle.CurrentStageKey__c, movedAt)
        );
      }
    }

    Savepoint beforeTransition = Database.setSavepoint();
    try {
      // Nesta ordem: a regra SingleOpenStage recusa duas passagens abertas.
      update as system closedEntries;
      insert as system nextEntries;
      update as system lifecycles;
    } catch (Exception e) {
      Database.rollback(beforeTransition);
      throw e;
    }
  }

  private LifecycleStageHistory__c newEntry(
    Id lifecycleId,
    String stageKey,
    Datetime enteredAt
  ) {
    return new LifecycleStageHistory__c(
      Lifecycle__c = lifecycleId,
      StageKey__c = stageKey,
      EnteredAt__c = enteredAt,
      EnteredBy__c = UserInfo.getUserId()
    );
  }

  private void requireDuplicate(Database.SaveResult result) {
    for (Database.Error error : result.getErrors()) {
      if (error.getStatusCode() != StatusCode.DUPLICATE_VALUE) {
        throw new LifecycleException(
          'The Lifecycle could not be created: ' + error.getMessage()
        );
      }
    }
  }
}
