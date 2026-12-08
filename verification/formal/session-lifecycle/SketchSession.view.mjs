export const title = "Padraw SketchSessionController Lifecycle";

export const colors = {
  idle: "tan",
  wheel: "purple",
  capture: "orange",
  drawing: "blue",
  completed: "teal",
  failed: "pink",
};

export const group = (v) => {
  switch (v.phase) {
    case "idle":
      return "idle";
    case "pickingOrigin":
      return "wheel";
    case "capturingRegion":
      return "capture";
    case "drawing":
      return "drawing";
    case "completed":
      return "completed";
    case "failed":
      return "failed";
    default:
      return "idle";
  }
};

export const state = (v) => {
  const stageTag = v.stageVisible ? "stage shown" : "stage hidden";
  const wheelTag = v.wheelActive ? "wheel open" : null;
  const markupTag = v.markupDriverOpen ? "iPad live" : null;

  if (v.phase === "idle") {
    return v.stageVisible ? "Idle (ghost stage shown!)" : "Idle";
  }
  if (v.phase === "pickingOrigin") {
    return `Wheel open over ${v.phaseBeforeWheel} (${stageTag})`;
  }
  if (v.phase === "capturingRegion") {
    return `Capturing region (${stageTag})`;
  }
  if (v.phase === "drawing") {
    const parts = [v.origin === "regionCapture" ? "Drawing capture" : "Drawing blank"];
    if (wheelTag) parts.push(wheelTag);
    if (!markupTag) parts.push("iPad closed!");
    return parts.join(" · ");
  }
  if (v.phase === "completed") {
    const crop = v.isCropped ? "cropped" : "full";
    const saved = v.savedURLPresent ? "saved" : "unsaved";
    return `Completed (${crop}, ${saved})`;
  }
  if (v.phase === "failed") {
    return `Failed (${stageTag})`;
  }
  return v.phase;
};

export const step = (action, from, to) => {
  switch (action) {
    case "HotkeyPressed":
      return "user presses hotkey";
    case "WheelCancelled":
      return "user dismisses wheel";
    case "StartBlankSheet":
      return from.wheelActive ? "user picks blank sheet from wheel" : "user starts blank sheet";
    case "StartRegionCapture":
      return from.wheelActive ? "user picks region capture from wheel" : "user starts region capture";
    case "RegionCaptureComplete":
      return "user finishes region capture";
    case "RegionCaptureCancel":
      return "user cancels region capture";
    case "RegionCaptureFail":
      return to.phase === "failed" ? "region capture fails (e.g. permission denied)" : null;
    case "RemoteDeviceConnected":
      return "iPad connects to session";
    case "RemoteMarkupComplete":
      return to.phase === "completed" ? "iPad finishes drawing" : null;
    case "RemoteMarkupDisconnect":
      return to.phase === "failed" ? "iPad disconnects" : null;
    case "FinishFromMac":
      return "user clicks Done on Mac";
    case "ToggleAutoCrop":
      return to.isCropped ? "user switches to auto-cropped" : "user switches to full sheet";
    case "SaveToArchive":
      return "user saves to archive";
    case "ResumeSketch":
      return "user clicks Resume (补两笔)";
    case "DiscardSession":
      return "user clicks Discard (restores clipboard)";
    case "CloseSession":
      return "user clicks Close (keeps clipboard)";
    case "BoundReached":
      return "bound reached";
    default:
      return action;
  }
};
