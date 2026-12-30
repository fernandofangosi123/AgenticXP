/**
 * Grava Lifecycles novos com a primeira passagem do histórico.
 *
 * Usa without sharing e system mode porque os usuários comuns só têm leitura desses objetos, e quem
 * só lê o registro de origem também provoca a criação. Quem chama deve conferir antes a leitura.
 */
public without sharing class LifecycleWriter {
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
          entries.add(firstEntry(results[i].getId(), lifecycles[i]));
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

  private LifecycleStageHistory__c firstEntry(
    Id lifecycleId,
    Lifecycle__c lifecycle
  ) {
    return new LifecycleStageHistory__c(
      Lifecycle__c = lifecycleId,
      StageKey__c = lifecycle.CurrentStageKey__c,
      EnteredAt__c = System.now(),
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
