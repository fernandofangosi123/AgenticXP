/**
 * Regra que liga o fechamento dos registros de origem à situação do Lifecycle.
 */
public interface ILifecycleClosureService {
  /**
   * Aplica a regra aos registros que estão sendo fechados e devolve os que não podem fechar, por terem
   * o Lifecycle em aberto. Se o usuário tiver a Custom Permission CloseWithOpenLifecycle, nenhum é
   * barrado: os Lifecycles em aberto são cancelados.
   */
  Set<Id> enforce(Set<Id> recordIds);
  /**
   * Cancela os Lifecycles em aberto dos registros, sem exigir a Custom Permission. Para fechamentos
   * sempre permitidos, como a perda de uma Opportunity.
   */
  void cancelOpen(Set<Id> recordIds);
}
