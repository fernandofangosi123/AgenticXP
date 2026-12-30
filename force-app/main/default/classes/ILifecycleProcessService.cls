/**
 * Leitura validada da configuração dos processos. Os métodos lançam LifecycleConfigException
 * quando a configuração está errada.
 */
public interface ILifecycleProcessService {
  /** Devolve a única versão ativa do processo. */
  LifecycleProcessConfig getActiveVersion(
    String processName,
    Schema.SObjectType objectType
  );
  /** Devolve uma versão específica, ativa ou não. */
  LifecycleProcessConfig getVersion(
    String processName,
    Integer version,
    Schema.SObjectType objectType
  );
  /**
   * Devolve várias versões de uma vez, com uma única consulta. A chave do resultado vem de
   * LifecycleProcessConfig.keyOf.
   */
  Map<String, LifecycleProcessConfig> getVersions(
    Map<String, Set<Integer>> versionsByProcess,
    Schema.SObjectType objectType
  );
}
