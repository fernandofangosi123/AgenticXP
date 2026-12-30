/**
 * Regras de criação e consulta dos Lifecycles.
 */
public interface ILifecycleService {
  /**
   * Devolve o Lifecycle de cada registro e cria os que faltam. Todos os registros devem ser do mesmo
   * objeto. Se o usuário não puder ler algum deles, lança LifecycleAccessException e nada é criado.
   */
  Map<Id, LifecycleState> getOrCreate(Set<Id> recordIds, String processName);
}
