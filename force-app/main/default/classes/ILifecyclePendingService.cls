/**
 * Avaliação dos campos obrigatórios de um stage.
 */
public interface ILifecyclePendingService {
  /**
   * Devolve as pendências de cada registro no stage informado. Todos os registros devem ser do mesmo
   * objeto. Lê os valores em system mode: quem chama deve conferir antes a leitura dos registros.
   */
  Map<Id, LifecyclePending> evaluate(
    Map<Id, LifecycleProcessConfig.Stage> stageByRecordId,
    Schema.SObjectType objectType
  );
}
