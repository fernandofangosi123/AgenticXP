/**
 * Consultas às versões dos processos de Lifecycle.
 */
public interface ILifecycleProcessSelector {
  /** Devolve todas as versões do processo, ativas ou não. */
  List<LifecycleProcess__mdt> selectByProcess(String processName);
}
