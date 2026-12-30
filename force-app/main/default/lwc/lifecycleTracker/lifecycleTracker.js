import { LightningElement, api } from "lwc";
import openRecord from "@salesforce/apex/LifecycleController.openRecord";
import { LABELS } from "./labels";

const DEFAULT_ICON = "standard:stage";
const SITUATIONS = {
  completed: { label: LABELS.stageCompleted, icon: "utility:success" },
  current: { label: LABELS.stageCurrent, icon: "utility:location" },
  upcoming: { label: LABELS.stageUpcoming, icon: "utility:clock" },
  cancelled: { label: LABELS.stageCancelled, icon: "utility:ban" },
  notReached: { label: LABELS.stageNotReached, icon: "utility:dash" }
};

/** Mostra o Lifecycle do registro em uma trilha de stages. */
export default class LifecycleTracker extends LightningElement {
  @api recordId;
  @api objectApiName;
  /** Nome do processo, definido no Lightning App Builder. */
  @api processName;

  labels = LABELS;
  isLoading = true;
  errorMessage;
  lifecycle;
  selectedIndex = 0;

  connectedCallback() {
    this.load();
  }

  async load() {
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      this.lifecycle = await openRecord({
        recordId: this.recordId,
        processName: this.processName
      });
      this.selectedIndex = Math.max(this.currentIndex, 0);
    } catch (error) {
      this.lifecycle = undefined;
      this.errorMessage = error?.body?.message ?? LABELS.errorTitle;
    } finally {
      this.isLoading = false;
    }
  }

  get currentIndex() {
    return this.lifecycle.stages.findIndex(
      (stage) => stage.key === this.lifecycle.currentStageKey
    );
  }

  get configurationError() {
    return this.lifecycle?.configurationError;
  }

  get isClosedWithoutLifecycle() {
    return this.lifecycle?.isClosedWithoutLifecycle;
  }

  get isCompleted() {
    return this.lifecycle.status === "Completed";
  }

  get isCancelled() {
    return this.lifecycle.status === "Cancelled";
  }

  get stages() {
    return this.lifecycle.stages.map((stage, index) => {
      const situation = this.situationOf(index);
      const isSelected = index === this.selectedIndex;
      const pendingTotal =
        situation === "current" ? (this.lifecycle.pending?.total ?? 0) : 0;
      return {
        key: stage.key,
        index,
        tabId: `tab-${index}`,
        label: stage.label || stage.key,
        icon: stage.icon || DEFAULT_ICON,
        situationLabel: SITUATIONS[situation].label,
        situationIcon: SITUATIONS[situation].icon,
        ariaCurrent: situation === "current" ? "step" : null,
        ariaSelected: String(isSelected),
        tabIndex: isSelected ? "0" : "-1",
        className: `stage stage_${situation}`,
        pendingLabel:
          pendingTotal > 0
            ? LABELS.pendingCount.replace("{0}", pendingTotal)
            : null
      };
    });
  }

  get selectedStage() {
    return this.lifecycle.stages[this.selectedIndex];
  }

  get selectedTabId() {
    return `tab-${this.selectedIndex}`;
  }

  situationOf(index) {
    if (this.isCompleted || index < this.currentIndex) {
      return "completed";
    }
    if (index === this.currentIndex) {
      return this.isCancelled ? "cancelled" : "current";
    }
    return this.isCancelled ? "notReached" : "upcoming";
  }

  handleStageClick(event) {
    this.selectedIndex = Number(event.currentTarget.dataset.index);
  }

  // Teclado do padrão de abas: as setas percorrem os stages, e Tab segue para os campos.
  handleKeydown(event) {
    const total = this.lifecycle.stages.length;
    const targets = {
      ArrowRight: (this.selectedIndex + 1) % total,
      ArrowLeft: (this.selectedIndex - 1 + total) % total,
      Home: 0,
      End: total - 1
    };
    const target = targets[event.key];
    if (target === undefined) {
      return;
    }
    event.preventDefault();
    this.selectedIndex = target;
    this.template.querySelector(`[data-index="${target}"]`).focus();
  }
}
