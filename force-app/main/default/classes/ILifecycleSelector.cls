/**
 * Consultas aos Lifecycles.
 */
public interface ILifecycleSelector {
  /**
   * Devolve os Lifecycles dos registros de origem, mesmo os que não foram compartilhados com o
   * usuário. Quem chama deve conferir antes a leitura dos registros de origem.
   */
  List<Lifecycle__c> selectByRecordIds(Set<Id> recordIds);
  /**
   * Igual a selectByRecordIds, mas trava os Lifecycles até o fim da transação. Lança QueryException se
   * outra transação não liberar a trava a tempo.
   */
  List<Lifecycle__c> selectByRecordIdsForUpdate(Set<Id> recordIds);
}
