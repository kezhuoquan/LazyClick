(() => {
  "use strict";

  const mappings = {
    power: {
      title: "电源",
      primary: "未设置 · 保留系统行为",
      secondaryLabel: "静音 + 电源",
      secondary: "未设置"
    },
    ringUp: {
      title: "方向上",
      primary: "方向 ↑（可按住）",
      secondaryLabel: "静音 + 方向上",
      secondary: "⇧ ↑ · 扩展选区"
    },
    ringRight: {
      title: "方向右",
      primary: "方向 →（可按住）",
      secondaryLabel: "静音 + 方向右",
      secondary: "⇧ → · 扩展选区"
    },
    ringDown: {
      title: "方向下",
      primary: "方向 ↓（可按住）",
      secondaryLabel: "静音 + 方向下",
      secondary: "⇧ ↓ · 扩展选区"
    },
    ringLeft: {
      title: "方向左",
      primary: "方向 ←（可按住）",
      secondaryLabel: "静音 + 方向左",
      secondary: "⇧ ← · 扩展选区"
    },
    center: {
      title: "中间键",
      primary: "Return",
      secondaryLabel: "静音 + 中间键",
      secondary: "鼠标右键"
    },
    siri: {
      title: "Siri",
      primary: "按住语音输入",
      secondaryLabel: "静音 + Siri",
      secondary: "未设置",
      note: "按住开始 · 松开结束"
    },
    back: {
      title: "返回",
      primary: "Esc",
      secondaryLabel: "静音 + 返回",
      secondary: "未设置"
    },
    tv: {
      title: "电视",
      primary: "调度中心 · ⌃↑",
      secondaryLabel: "静音 + 电视",
      secondary: "切换 App · ⌘Tab"
    },
    playPause: {
      title: "播放/暂停",
      primary: "播放/暂停",
      secondaryLabel: "静音 + 播放/暂停",
      secondary: "下一首"
    },
    mute: {
      title: "静音",
      primary: "静音",
      secondaryLabel: "当前修饰键",
      secondary: "按住组合其他键，或滑动拖拽",
      note: "短按执行功能 · 按住用于组合"
    },
    volumeUp: {
      title: "音量加",
      primary: "音量增加",
      secondaryLabel: "静音 + 音量加",
      secondary: "屏幕亮度增加"
    },
    volumeDown: {
      title: "音量减",
      primary: "音量降低",
      secondaryLabel: "静音 + 音量减",
      secondary: "屏幕亮度降低"
    }
  };

  const preview = document.querySelector(".app-preview");
  const remoteKeys = Array.from(document.querySelectorAll("[data-control]"));
  const enabledControl = document.querySelector("#preview-enabled");
  const controlTitle = document.querySelector("#mapping-control");
  const primaryAction = document.querySelector("#mapping-primary");
  const secondaryLabel = document.querySelector("#mapping-secondary-label");
  const secondaryAction = document.querySelector("#mapping-secondary");
  const mappingNote = document.querySelector("#mapping-note");
  const deviceStatus = document.querySelector("#preview-device-status");
  let selectedControl = "volumeDown";

  function selectedNote() {
    return mappings[selectedControl].note || "全局配置 · 自动保存";
  }

  function selectControl(control) {
    const mapping = mappings[control];
    if (!mapping || !enabledControl?.checked) return;

    selectedControl = control;
    remoteKeys.forEach((key) => {
      const isSelected = key.dataset.control === control;
      key.classList.toggle("is-selected", isSelected);
      key.setAttribute("aria-pressed", String(isSelected));
    });

    controlTitle.textContent = mapping.title;
    primaryAction.textContent = mapping.primary;
    secondaryLabel.textContent = mapping.secondaryLabel;
    secondaryAction.textContent = mapping.secondary;
    mappingNote.textContent = selectedNote();
  }

  remoteKeys.forEach((key) => {
    key.addEventListener("click", () => selectControl(key.dataset.control));
  });

  enabledControl?.addEventListener("change", () => {
    const isEnabled = enabledControl.checked;
    preview?.classList.toggle("is-paused", !isEnabled);
    remoteKeys.forEach((key) => { key.disabled = !isEnabled; });
    deviceStatus.textContent = isEnabled ? "82% · 已连接" : "控制已暂停";
    mappingNote.textContent = isEnabled ? selectedNote() : "控制已暂停 · 设置仍会保留";
  });

  const copyButton = document.querySelector("#copy-command");
  const command = document.querySelector("#build-command");

  function fallbackCopy(text) {
    const textArea = document.createElement("textarea");
    textArea.value = text;
    textArea.setAttribute("readonly", "");
    textArea.style.position = "fixed";
    textArea.style.opacity = "0";
    document.body.appendChild(textArea);
    textArea.select();

    let copied = false;
    try {
      copied = document.execCommand("copy");
    } catch {
      copied = false;
    }
    textArea.remove();
    return copied;
  }

  copyButton?.addEventListener("click", async () => {
    const label = copyButton.querySelector("span");
    const text = command?.textContent.trim() || "";
    let copied = false;

    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(text);
        copied = true;
      } else {
        copied = fallbackCopy(text);
      }
    } catch {
      copied = fallbackCopy(text);
    }

    label.textContent = copied ? "已复制" : "请手动复制";
    copyButton.setAttribute("aria-label", copied ? "构建命令已复制" : "复制失败，请手动选择命令");
    window.setTimeout(() => {
      label.textContent = "复制";
      copyButton.setAttribute("aria-label", "复制构建命令");
    }, 1800);
  });
})();
