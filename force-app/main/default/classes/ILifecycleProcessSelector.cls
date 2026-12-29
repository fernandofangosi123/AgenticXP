/**
 * Consultas às versões dos processos de Lifecycle.
 */
public interface ILifecycleProcessSelector {
  /** Devolve todas as versões do processo, ativas ou não. */
  List<Lifecycle_Process__mdt> selectByProcess(String processName);
}
