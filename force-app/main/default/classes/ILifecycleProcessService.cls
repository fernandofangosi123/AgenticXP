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
}
