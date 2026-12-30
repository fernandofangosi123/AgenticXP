/**
 * Regras de criação, consulta e avanço dos Lifecycles.
 */
public interface ILifecycleService {
  /**
   * Devolve o Lifecycle de cada registro e cria os que faltam. Todos os registros devem ser do mesmo
   * objeto, até 200 por chamada. Se o usuário não puder ler algum deles, lança
   * LifecycleAccessException e nada é criado.
   */
  Map<Id, LifecycleState> getOrCreate(Set<Id> recordIds, String processName);
  /**
   * Avança cada Lifecycle para o próximo stage, ou o conclui se estiver no último, e devolve a nova
   * situação. Recebe, por registro, a key do stage que o usuário via. Todos os registros devem ser do
   * mesmo objeto, até 200 por chamada. Se um deles não puder avançar, nenhum avança: lança
   * LifecycleAccessException sem acesso de edição, LifecycleConfigException se a configuração estiver
   * errada ou LifecycleAdvanceException nos demais casos.
   */
  Map<Id, LifecycleState> advance(
    Map<Id, String> expectedStageByRecordId,
    String processName
  );
}
