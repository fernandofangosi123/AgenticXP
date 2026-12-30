import { LightningElement, api, wire } from "lwc";
import { getRecord } from "lightning/uiRecordApi";
import advanceStage from "@salesforce/apex/LifecycleController.advanceStage";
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
  hasRefreshError = false;
  advanceError;
  isAdvancing = false;
  mustFocusStage = false;
  /** Campos do stage atual, no formato do LDS; só muda quando a lista de campos muda. */
  watchedFields;
  isFirstRecordValue = true;
  lastRequest = 0;

  // Recalcula as pendências quando o registro é editado em outra parte da página.
  @wire(getRecord, {
    recordId: "$recordId",
    optionalFields: "$watchedFields"
  })
  wiredRecord({ data, error }) {
    if (error) {
      this.hasRefreshError = true;
    } else if (data) {
      if (!this.isFirstRecordValue) {
        this.refresh();
      }
      this.isFirstRecordValue = false;
    }
  }

  connectedCallback() {
    this.load();
  }

  // O avanço troca o painel que tinha o foco: sem isto, o teclado voltaria ao início da página.
  renderedCallback() {
    if (this.mustFocusStage) {
      this.mustFocusStage = false;
      this.template.querySelector('[aria-selected="true"]')?.focus();
    }
  }

  async load() {
    this.isLoading = true;
    this.errorMessage = undefined;
    try {
      this.showLifecycle(await this.requestLifecycle());
    } catch (error) {
      this.lifecycle = undefined;
      this.errorMessage = error?.body?.message ?? LABELS.errorTitle;
    } finally {
      this.isLoading = false;
    }
  }

  // Atualiza sem esconder o formulário, que pode ter texto ainda não salvo.
  async refresh() {
    this.lastRequest++;
    const request = this.lastRequest;
    try {
      const lifecycle = await this.requestLifecycle();
      // Salvar e a notificação do LDS podem pedir a atualização juntos: vale a resposta mais nova.
      if (request === this.lastRequest) {
        this.showLifecycle(lifecycle);
      }
    } catch {
      this.hasRefreshError = true;
    }
  }

  handleSaved() {
    this.advanceError = undefined;
    this.refresh();
  }

  async handleAdvance() {
    const { currentStageKey, status } = this.lifecycle;
    this.isAdvancing = true;
    this.advanceError = undefined;
    try {
      const lifecycle = await advanceStage({
        recordId: this.recordId,
        processName: this.processName,
        expectedStageKey: currentStageKey
      });
      // Descarta atualizações pedidas antes do avanço, que trariam o stage anterior.
      this.lastRequest++;
      this.showLifecycle(lifecycle);
    } catch (error) {
      this.advanceError = error?.body?.message ?? LABELS.advanceError;
      // Outra pessoa pode ter mudado o stage: mostra a situação atual.
      await this.refresh();
    } finally {
      this.isAdvancing = false;
    }
    this.mustFocusStage =
      this.lifecycle.currentStageKey !== currentStageKey ||
      this.lifecycle.status !== status;
  }

  requestLifecycle() {
    return openRecord({
      recordId: this.recordId,
      processName: this.processName
    });
  }

  showLifecycle(lifecycle) {
    const previousStageKey = this.lifecycle?.currentStageKey;
    this.lifecycle = lifecycle;
    this.hasRefreshError = false;
    if (lifecycle.currentStageKey !== previousStageKey) {
      this.selectedIndex = Math.max(this.currentIndex, 0);
    }
    this.watchCurrentStage();
  }

  // Uma lista nova com os mesmos campos faria o LDS responder de novo, sem fim.
  watchCurrentStage() {
    const fields = (this.currentStage?.fields ?? []).map(
      (field) => `${this.objectApiName}.${field.apiName}`
    );
    if (fields.join() !== (this.watchedFields ?? []).join()) {
      this.isFirstRecordValue = true;
      this.watchedFields = fields.length > 0 ? fields : undefined;
    }
  }

  get currentStage() {
    return this.lifecycle.stages[this.currentIndex];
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

  // O stage atual continua na página, oculto, durante a consulta a outro: o texto digitado não se perde.
  get panels() {
    const isCurrentSelected = this.selectedIndex === this.currentIndex;
    const panels = [
      {
        key: this.currentStage.key,
        stage: this.currentStage,
        pending: this.lifecycle.pending,
        isEditable: this.lifecycle.canEdit && this.lifecycle.status === "Open",
        isLast: this.currentIndex === this.lifecycle.stages.length - 1,
        className: isCurrentSelected ? "" : "slds-hide"
      }
    ];
    if (!isCurrentSelected) {
      const stage = this.lifecycle.stages[this.selectedIndex];
      panels.push({ key: stage.key, stage, isEditable: false, className: "" });
    }
    return panels;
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
