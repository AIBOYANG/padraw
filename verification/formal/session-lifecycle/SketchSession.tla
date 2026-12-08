---------------------------- MODULE SketchSession ----------------------------
EXTENDS Integers, FiniteSets

(*
  Formal behavioral model of Padraw's SketchSessionController
  ---------------------------------------------------------
  Source files modeled (confirmed against commit 9e41e3a):
    - Packages/PadrawKit/Sources/PadrawSession/SessionState.swift
    - Packages/PadrawKit/Sources/PadrawSession/SketchSessionController.swift
    - Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+RoundLifecycle.swift
    - Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+StageActions.swift

  Each action below maps 1-to-1 to a @MainActor atomic step between `await`
  suspension points in SketchSessionController.
*)

CONSTANT MaxToken \* Upper bound on sessionToken increments (e.g. 2 or 3)

Phases == {"idle", "pickingOrigin", "capturingRegion", "drawing", "completed", "failed"}
OptionalPhases == Phases \cup {"none"}
Origins == {"none", "blankSheet", "regionCapture"}
ClipboardValues == {"userOriginal", "finishedCropped", "finishedFull"}
OptionalClipboard == ClipboardValues \cup {"none"}

VARIABLES
    phase,                   \* SketchSessionController.phase
    stageVisible,            \* StagePresenter panel visibility
    wheelActive,             \* wheelTask != nil (LaunchWheelPresenter visible)
    phaseBeforeWheel,        \* SketchSessionController.phaseBeforeWheel
    savedSessionToken,       \* presentWheel closure's savedSessionToken
    sessionToken,            \* SketchSessionController.sessionToken
    isMarkupActive,          \* SketchSessionController.isMarkupActive
    markupDriverOpen,        \* Underlying MarkupDriver open-session state
    deviceConnected,         \* MarkupConnectionMode.automated(_, isConnected)
    pendingMarkupTokens,     \* In-flight async callbacks carrying captured token
    captureActive,           \* activeCaptureTask != nil
    captureToken,            \* prepareBaseImage's captured token
    captureHadVisibleStage,  \* startSession's local `hadVisibleStage` across await
    origin,                  \* Current round's SketchOrigin
    hasOriginalBase,         \* originalBase != nil
    hasArchivedModel,        \* lastArchivedModel != nil
    lastDispatchDoubleBaked, \* TRUE if resume sent flattened artwork + archivedModel
    isCropped,               \* completed phase's isCropped flag
    savedCroppedCount,       \* Archive write count for isCropped = TRUE in current round
    savedFullCount,          \* Archive write count for isCropped = FALSE in current round
    savedURLPresent,         \* completed phase's savedURL != nil
    clipboard,               \* Current system clipboard content
    clipboardSnapshot        \* preSessionClipboardSnapshot

vars == <<
    phase, stageVisible, wheelActive, phaseBeforeWheel, savedSessionToken,
    sessionToken, isMarkupActive, markupDriverOpen, deviceConnected,
    pendingMarkupTokens, captureActive, captureToken, captureHadVisibleStage,
    origin, hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
    isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
    clipboard, clipboardSnapshot
>>

IsStageVisiblePhase(p) == p \in {"drawing", "completed", "failed"}

TypeOK ==
    /\ phase \in Phases
    /\ stageVisible \in BOOLEAN
    /\ wheelActive \in BOOLEAN
    /\ phaseBeforeWheel \in OptionalPhases
    /\ savedSessionToken \in 0..MaxToken
    /\ sessionToken \in 0..MaxToken
    /\ isMarkupActive \in BOOLEAN
    /\ markupDriverOpen \in BOOLEAN
    /\ deviceConnected \in BOOLEAN
    /\ pendingMarkupTokens \subseteq (1..MaxToken)
    /\ captureActive \in BOOLEAN
    /\ captureToken \in 0..MaxToken
    /\ captureHadVisibleStage \in BOOLEAN
    /\ origin \in Origins
    /\ hasOriginalBase \in BOOLEAN
    /\ hasArchivedModel \in BOOLEAN
    /\ lastDispatchDoubleBaked \in BOOLEAN
    /\ isCropped \in BOOLEAN
    /\ savedCroppedCount \in 0..2
    /\ savedFullCount \in 0..2
    /\ savedURLPresent \in BOOLEAN
    /\ clipboard \in ClipboardValues
    /\ clipboardSnapshot \in OptionalClipboard

Init ==
    /\ phase = "idle"
    /\ stageVisible = FALSE
    /\ wheelActive = FALSE
    /\ phaseBeforeWheel = "none"
    /\ savedSessionToken = 0
    /\ sessionToken = 0
    /\ isMarkupActive = FALSE
    /\ markupDriverOpen = FALSE
    /\ deviceConnected = FALSE
    /\ pendingMarkupTokens = {}
    /\ captureActive = FALSE
    /\ captureToken = 0
    /\ captureHadVisibleStage = FALSE
    /\ origin = "none"
    /\ hasOriginalBase = FALSE
    /\ hasArchivedModel = FALSE
    /\ lastDispatchDoubleBaked = FALSE
    /\ isCropped = FALSE
    /\ savedCroppedCount = 0
    /\ savedFullCount = 0
    /\ savedURLPresent = FALSE
    /\ clipboard = "userOriginal"
    /\ clipboardSnapshot = "none"

\* ---------------------------------------------------------------------------
\* Action 1: Global hotkey pressed -> presentWheel (SketchSessionController.swift:165-197)
\* Can be triggered in ANY phase, including while wheel is already open (replaces
\* prior wheelTask while preserving original phaseBeforeWheel).
\* ---------------------------------------------------------------------------
HotkeyPressed ==
    /\ phaseBeforeWheel' = IF phaseBeforeWheel /= "none" THEN phaseBeforeWheel ELSE phase
    /\ phase' = "pickingOrigin"
    /\ wheelActive' = TRUE
    /\ savedSessionToken' = sessionToken
    /\ UNCHANGED <<
        stageVisible, sessionToken, isMarkupActive, markupDriverOpen, deviceConnected,
        pendingMarkupTokens, captureActive, captureToken, captureHadVisibleStage,
        origin, hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 2: Launch wheel dismissed without choosing an origin (SketchSessionController.swift:184-193)
\* Restores phaseBeforeWheel (which may have been updated by RemoteDeviceConnected).
\* ---------------------------------------------------------------------------
WheelCancelled ==
    /\ wheelActive
    /\ wheelActive' = FALSE
    /\ phaseBeforeWheel' = "none"
    /\ phase' = IF phase = "pickingOrigin" /\ sessionToken = savedSessionToken
                THEN phaseBeforeWheel
                ELSE phase
    /\ UNCHANGED <<
        stageVisible, savedSessionToken, sessionToken, isMarkupActive,
        markupDriverOpen, deviceConnected, pendingMarkupTokens, captureActive, captureToken,
        captureHadVisibleStage, origin, hasOriginalBase, hasArchivedModel,
        lastDispatchDoubleBaked, isCropped, savedCroppedCount, savedFullCount,
        savedURLPresent, clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 3: Start blankSheet directly (MenuBar quick action) or from LaunchWheel
\* (SketchSessionController.swift:108-139 + beginDrawingRound:38-86)
\* ---------------------------------------------------------------------------
StartBlankSheet ==
    /\ sessionToken < MaxToken
    /\ LET nextTok == sessionToken + 1 IN
        /\ sessionToken' = nextTok
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ captureActive' = FALSE
        /\ captureToken' = 0
        /\ captureHadVisibleStage' = FALSE
        /\ origin' = "blankSheet"
        /\ hasOriginalBase' = TRUE
        /\ hasArchivedModel' = FALSE
        /\ lastDispatchDoubleBaked' = FALSE
        /\ isCropped' = FALSE
        /\ savedCroppedCount' = 0
        /\ savedFullCount' = 0
        /\ savedURLPresent' = FALSE
        /\ clipboardSnapshot' = clipboard
        /\ isMarkupActive' = TRUE
        /\ markupDriverOpen' = TRUE
        /\ deviceConnected' = FALSE
        /\ pendingMarkupTokens' = pendingMarkupTokens \cup {nextTok}
        /\ phase' = "drawing"
        /\ stageVisible' = TRUE
        /\ UNCHANGED <<savedSessionToken, clipboard>>

\* ---------------------------------------------------------------------------
\* Action 4: Start regionCapture (either directly or after choosing from wheel)
\* Models SketchSessionController.swift:108-119 up to `await captureTask.value`.
\* Stage visibility is tracked explicitly via `isStageVisible` (stageVisible).
\* ---------------------------------------------------------------------------
StartRegionCapture ==
    /\ sessionToken < MaxToken
    /\ LET nextTok == sessionToken + 1 IN
        /\ sessionToken' = nextTok
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ captureActive' = TRUE
        /\ captureToken' = nextTok
        /\ captureHadVisibleStage' = stageVisible
        /\ isMarkupActive' = FALSE
        /\ markupDriverOpen' = FALSE
        /\ deviceConnected' = FALSE
        /\ origin' = "none"
        /\ hasOriginalBase' = FALSE
        /\ hasArchivedModel' = FALSE
        /\ lastDispatchDoubleBaked' = FALSE
        /\ isCropped' = FALSE
        /\ savedCroppedCount' = 0
        /\ savedFullCount' = 0
        /\ savedURLPresent' = FALSE
        /\ clipboardSnapshot' = clipboard
        /\ phase' = "capturingRegion"
        /\ UNCHANGED <<stageVisible, savedSessionToken, pendingMarkupTokens, clipboard>>

\* ---------------------------------------------------------------------------
\* Action 5a: Region capture completes with a CGImage
\* Models SketchSessionController.swift:119-134 + beginDrawingRound:38-86.
\* beginDrawingRound calls cancelWheelSelection() before presenting live Stage.
\* ---------------------------------------------------------------------------
RegionCaptureComplete ==
    /\ captureActive
    /\ captureActive' = FALSE
    /\ captureToken' = 0
    /\ captureHadVisibleStage' = FALSE
    /\ IF captureToken = sessionToken THEN
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ origin' = "regionCapture"
        /\ hasOriginalBase' = TRUE
        /\ isMarkupActive' = TRUE
        /\ markupDriverOpen' = TRUE
        /\ deviceConnected' = FALSE
        /\ pendingMarkupTokens' = pendingMarkupTokens \cup {sessionToken}
        /\ phase' = "drawing"
        /\ stageVisible' = TRUE
       ELSE
        UNCHANGED <<
            wheelActive, phaseBeforeWheel, origin, hasOriginalBase,
            isMarkupActive, markupDriverOpen, deviceConnected, pendingMarkupTokens,
            phase, stageVisible
          >>
    /\ UNCHANGED <<
        savedSessionToken, sessionToken,
        hasArchivedModel, lastDispatchDoubleBaked, isCropped,
        savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 5b: Region capture cancelled by user (returns nil)
\* Models SketchSessionController.swift:119-126:
\*   cancelWheelSelection(); preSessionClipboardSnapshot = nil;
\*   hideStageIfVisible(); phase = .idle
\* ---------------------------------------------------------------------------
RegionCaptureCancel ==
    /\ captureActive
    /\ captureActive' = FALSE
    /\ captureToken' = 0
    /\ captureHadVisibleStage' = FALSE
    /\ IF captureToken = sessionToken THEN
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ clipboardSnapshot' = "none"
        /\ stageVisible' = FALSE
        /\ phase' = "idle"
       ELSE
        UNCHANGED <<wheelActive, phaseBeforeWheel, clipboardSnapshot, stageVisible, phase>>
    /\ UNCHANGED <<
        savedSessionToken, sessionToken,
        isMarkupActive, markupDriverOpen, deviceConnected, pendingMarkupTokens, origin,
        hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard
       >>

\* ---------------------------------------------------------------------------
\* Action 5c: Region capture throws an error (e.g. Screen Recording denied)
\* Models SketchSessionController.swift:135-138 + failSessionPreservingClipboard:198-208.
\* ---------------------------------------------------------------------------
RegionCaptureFail ==
    /\ captureActive
    /\ captureActive' = FALSE
    /\ captureToken' = 0
    /\ captureHadVisibleStage' = FALSE
    /\ IF captureToken = sessionToken THEN
        /\ sessionToken < MaxToken
        /\ sessionToken' = sessionToken + 1
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ isMarkupActive' = FALSE
        /\ markupDriverOpen' = FALSE
        /\ deviceConnected' = FALSE
        /\ phase' = "failed"
        /\ stageVisible' = TRUE
       ELSE
        UNCHANGED <<
            sessionToken, wheelActive, phaseBeforeWheel,
            isMarkupActive, markupDriverOpen, deviceConnected,
            phase, stageVisible
          >>
    /\ UNCHANGED <<
        savedSessionToken, pendingMarkupTokens, origin,
        hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 6a: Remote Continuity callback delivers .deviceConnected
\* Models +RoundLifecycle.swift:88-116. Updates live connection indicator in
\* both .drawing and .pickingOrigin (overlaid on .drawing) without dismissing wheel.
\* Leaves tok in pendingMarkupTokens so remote completion/disconnect may still fire.
\* ---------------------------------------------------------------------------
RemoteDeviceConnected(tok) ==
    /\ tok \in pendingMarkupTokens
    /\ tok = sessionToken
    /\ isMarkupActive
    /\ ~deviceConnected
    /\ (phase = "drawing" \/ (phase = "pickingOrigin" /\ phaseBeforeWheel = "drawing"))
    /\ deviceConnected' = TRUE
    /\ stageVisible' = TRUE
    /\ UNCHANGED <<
        phase, wheelActive, phaseBeforeWheel, savedSessionToken,
        sessionToken, isMarkupActive, markupDriverOpen, pendingMarkupTokens,
        captureActive, captureToken, captureHadVisibleStage, origin,
        hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 6b: Remote Continuity callback delivers completion (current or stale token)
\* Models +RoundLifecycle.swift:117-121 + completeCurrentRound:131-179.
\* ---------------------------------------------------------------------------
RemoteMarkupComplete(tok) ==
    /\ tok \in pendingMarkupTokens
    /\ pendingMarkupTokens' = pendingMarkupTokens \ {tok}
    /\ IF tok = sessionToken /\ isMarkupActive THEN
        /\ sessionToken < MaxToken
        /\ sessionToken' = sessionToken + 1
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ isMarkupActive' = FALSE
        /\ markupDriverOpen' = FALSE
        /\ deviceConnected' = FALSE
        /\ hasArchivedModel' = TRUE
        /\ isCropped' = (origin = "blankSheet")
        /\ savedCroppedCount' = 0
        /\ savedFullCount' = 0
        /\ savedURLPresent' = FALSE
        /\ clipboard' = IF origin = "blankSheet" THEN "finishedCropped" ELSE "finishedFull"
        /\ phase' = "completed"
        /\ stageVisible' = TRUE
       ELSE
        UNCHANGED <<
            sessionToken, wheelActive, phaseBeforeWheel, isMarkupActive,
            markupDriverOpen, deviceConnected, hasArchivedModel, isCropped,
            savedCroppedCount, savedFullCount, savedURLPresent,
            clipboard, phase, stageVisible
          >>
    /\ UNCHANGED <<
        savedSessionToken, captureActive, captureToken, captureHadVisibleStage,
        origin, hasOriginalBase, lastDispatchDoubleBaked, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 7: Remote Continuity callback delivers disconnect (current or stale token)
\* Models +RoundLifecycle.swift:122-128 + failSessionPreservingClipboard:198-208.
\* ---------------------------------------------------------------------------
RemoteMarkupDisconnect(tok) ==
    /\ tok \in pendingMarkupTokens
    /\ pendingMarkupTokens' = pendingMarkupTokens \ {tok}
    /\ IF tok = sessionToken /\ isMarkupActive THEN
        /\ sessionToken < MaxToken
        /\ sessionToken' = sessionToken + 1
        /\ wheelActive' = FALSE
        /\ phaseBeforeWheel' = "none"
        /\ isMarkupActive' = FALSE
        /\ markupDriverOpen' = FALSE
        /\ deviceConnected' = FALSE
        /\ phase' = "failed"
        /\ stageVisible' = TRUE
       ELSE
        UNCHANGED <<
            sessionToken, wheelActive, phaseBeforeWheel, isMarkupActive,
            markupDriverOpen, deviceConnected, phase, stageVisible
          >>
    /\ UNCHANGED <<
        savedSessionToken, captureActive, captureToken, captureHadVisibleStage,
        origin, hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, savedCroppedCount, savedFullCount, savedURLPresent,
        clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 8: User clicks "完成" on Mac Stage (+StageActions.swift:89-100)
\* ---------------------------------------------------------------------------
FinishFromMac ==
    /\ stageVisible
    /\ phase = "drawing"
    /\ sessionToken < MaxToken
    /\ sessionToken' = sessionToken + 1
    /\ isMarkupActive' = FALSE
    /\ markupDriverOpen' = FALSE
    /\ deviceConnected' = FALSE
    /\ hasArchivedModel' = TRUE
    /\ isCropped' = (origin = "blankSheet")
    /\ savedCroppedCount' = 0
    /\ savedFullCount' = 0
    /\ savedURLPresent' = FALSE
    /\ clipboard' = IF origin = "blankSheet" THEN "finishedCropped" ELSE "finishedFull"
    /\ phase' = "completed"
    /\ stageVisible' = TRUE
    /\ UNCHANGED <<
        wheelActive, phaseBeforeWheel, savedSessionToken, pendingMarkupTokens,
        captureActive, captureToken, captureHadVisibleStage, origin,
        hasOriginalBase, lastDispatchDoubleBaked, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 9: User toggles auto-crop on Completed Stage (+StageActions.swift:102-125)
\* ---------------------------------------------------------------------------
ToggleAutoCrop ==
    /\ stageVisible
    /\ phase = "completed"
    /\ origin = "blankSheet"
    /\ LET nextCrop == ~isCropped
           restoredSaved == IF nextCrop THEN savedCroppedCount > 0 ELSE savedFullCount > 0
       IN
        /\ isCropped' = nextCrop
        /\ savedURLPresent' = restoredSaved
        /\ clipboard' = IF nextCrop THEN "finishedCropped" ELSE "finishedFull"
    /\ UNCHANGED <<
        phase, stageVisible, wheelActive, phaseBeforeWheel, savedSessionToken,
        sessionToken, isMarkupActive, markupDriverOpen, deviceConnected, pendingMarkupTokens,
        captureActive, captureToken, captureHadVisibleStage, origin,
        hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        savedCroppedCount, savedFullCount, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 10: User clicks "保存" on Completed Stage (+StageActions.swift:127-163)
\* ---------------------------------------------------------------------------
SaveToArchive ==
    /\ stageVisible
    /\ phase = "completed"
    /\ LET alreadySaved == IF isCropped THEN savedCroppedCount > 0 ELSE savedFullCount > 0 IN
        IF ~savedURLPresent /\ ~alreadySaved THEN
            /\ savedCroppedCount' = IF isCropped THEN savedCroppedCount + 1 ELSE savedCroppedCount
            /\ savedFullCount' = IF ~isCropped THEN savedFullCount + 1 ELSE savedFullCount
            /\ savedURLPresent' = TRUE
        ELSE
            UNCHANGED <<savedCroppedCount, savedFullCount, savedURLPresent>>
    /\ UNCHANGED <<
        phase, stageVisible, wheelActive, phaseBeforeWheel, savedSessionToken,
        sessionToken, isMarkupActive, markupDriverOpen, deviceConnected, pendingMarkupTokens,
        captureActive, captureToken, captureHadVisibleStage, origin,
        hasOriginalBase, hasArchivedModel, lastDispatchDoubleBaked,
        isCropped, clipboard, clipboardSnapshot
       >>

\* ---------------------------------------------------------------------------
\* Action 11: User clicks "补两笔" on Completed Stage (+StageActions.swift:165-184)
\* ---------------------------------------------------------------------------
ResumeSketch ==
    /\ stageVisible
    /\ phase = "completed"
    /\ sessionToken < MaxToken
    /\ LET nextTok == sessionToken + 1 IN
        /\ sessionToken' = nextTok
        /\ lastDispatchDoubleBaked' = (hasArchivedModel /\ ~hasOriginalBase)
        /\ hasOriginalBase' = TRUE
        /\ isMarkupActive' = TRUE
        /\ markupDriverOpen' = TRUE
        /\ deviceConnected' = FALSE
        /\ pendingMarkupTokens' = pendingMarkupTokens \cup {nextTok}
        /\ phase' = "drawing"
        /\ stageVisible' = TRUE
        /\ UNCHANGED <<
            wheelActive, phaseBeforeWheel, savedSessionToken,
            captureActive, captureToken, captureHadVisibleStage, origin,
            hasArchivedModel, isCropped, savedCroppedCount, savedFullCount,
            savedURLPresent, clipboard, clipboardSnapshot
           >>

\* ---------------------------------------------------------------------------
\* Action 12: User clicks "放弃" on Stage (+StageActions.swift:191-212)
\* Restores preSessionClipboardSnapshot (calling hideAfterDiscardFeedback when
\* restored) and immediately marks isStageVisible = false, phase = .idle.
\* ---------------------------------------------------------------------------
DiscardSession ==
    /\ stageVisible
    /\ phase \in {"completed", "failed"}
    /\ sessionToken < MaxToken
    /\ sessionToken' = sessionToken + 1
    /\ wheelActive' = FALSE
    /\ phaseBeforeWheel' = "none"
    /\ captureActive' = FALSE
    /\ captureToken' = 0
    /\ captureHadVisibleStage' = FALSE
    /\ isMarkupActive' = FALSE
    /\ markupDriverOpen' = FALSE
    /\ deviceConnected' = FALSE
    /\ clipboard' = IF clipboardSnapshot /= "none" THEN clipboardSnapshot ELSE clipboard
    /\ clipboardSnapshot' = "none"
    /\ origin' = "none"
    /\ hasOriginalBase' = FALSE
    /\ hasArchivedModel' = FALSE
    /\ lastDispatchDoubleBaked' = FALSE
    /\ isCropped' = FALSE
    /\ savedCroppedCount' = 0
    /\ savedFullCount' = 0
    /\ savedURLPresent' = FALSE
    /\ stageVisible' = FALSE
    /\ phase' = "idle"
    /\ UNCHANGED <<savedSessionToken, pendingMarkupTokens>>

\* ---------------------------------------------------------------------------
\* Action 13: User clicks "关闭" on Stage (+StageActions.swift:214-223)
\* Keeps current clipboard content intact and resets session to idle.
\* ---------------------------------------------------------------------------
CloseSession ==
    /\ stageVisible
    /\ sessionToken < MaxToken
    /\ sessionToken' = sessionToken + 1
    /\ wheelActive' = FALSE
    /\ phaseBeforeWheel' = "none"
    /\ captureActive' = FALSE
    /\ captureToken' = 0
    /\ captureHadVisibleStage' = FALSE
    /\ isMarkupActive' = FALSE
    /\ markupDriverOpen' = FALSE
    /\ deviceConnected' = FALSE
    /\ clipboardSnapshot' = "none"
    /\ origin' = "none"
    /\ hasOriginalBase' = FALSE
    /\ hasArchivedModel' = FALSE
    /\ lastDispatchDoubleBaked' = FALSE
    /\ isCropped' = FALSE
    /\ savedCroppedCount' = 0
    /\ savedFullCount' = 0
    /\ savedURLPresent' = FALSE
    /\ stageVisible' = FALSE
    /\ phase' = "idle"
    /\ UNCHANGED <<savedSessionToken, pendingMarkupTokens, clipboard>>

\* Terminal stutter step at token bound so TLC does not report artificial bound deadlocks
BoundReached ==
    /\ sessionToken = MaxToken
    /\ ~wheelActive
    /\ ~captureActive
    /\ pendingMarkupTokens = {}
    /\ UNCHANGED vars

Next ==
    \/ HotkeyPressed
    \/ WheelCancelled
    \/ StartBlankSheet
    \/ StartRegionCapture
    \/ RegionCaptureComplete
    \/ RegionCaptureCancel
    \/ RegionCaptureFail
    \/ \E tok \in pendingMarkupTokens : RemoteDeviceConnected(tok)
    \/ \E tok \in pendingMarkupTokens : RemoteMarkupComplete(tok)
    \/ \E tok \in pendingMarkupTokens : RemoteMarkupDisconnect(tok)
    \/ FinishFromMac
    \/ ToggleAutoCrop
    \/ SaveToArchive
    \/ ResumeSketch
    \/ DiscardSession
    \/ CloseSession
    \/ BoundReached

Spec == Init /\ [][Next]_vars

\* ===========================================================================
\* Safety Invariants (User-Visible Promises)
\* ===========================================================================

\* 1. Stage window visibility must always match the session phase:
\*    - Never leave a ghost Stage floating while phase is idle.
\*    - Always show the Stage during drawing, completed, and failed phases.
StageMatchesPhase ==
    /\ (phase = "idle" => ~stageVisible)
    /\ (phase \in {"drawing", "completed", "failed"} => stageVisible)

\* 2. Continuity Markup driver must stay strictly in sync with controller state,
\*    and must never leak open outside drawing (or wheel overlaid on drawing).
MarkupLifecycleConsistent ==
    /\ (isMarkupActive = markupDriverOpen)
    /\ (isMarkupActive =>
            phase = "drawing" \/ (phase = "pickingOrigin" /\ phaseBeforeWheel = "drawing"))
    /\ (phase = "drawing" => isMarkupActive)

\* 3. Wheel must never remain stranded on screen once a session enters drawing.
NoOrphanWheelInDrawing ==
    (phase = "drawing") => ~wheelActive

\* 4. Resuming a sketch ("补两笔") must never double-bake ink by sending a
\*    flattened image alongside an archivedModel.
NoGhostOverlayOnResume ==
    ~lastDispatchDoubleBaked

\* 5. Saving to archive must be idempotent per crop state and match savedURLPresent.
ArchiveIdempotency ==
    /\ savedCroppedCount <= 1
    /\ savedFullCount <= 1
    /\ (phase = "completed" =>
            savedURLPresent = (IF isCropped THEN savedCroppedCount = 1 ELSE savedFullCount = 1))

\* 6. Clipboard snapshot is held whenever a session is active, and cleared in idle.
ClipboardSnapshotDiscipline ==
    /\ (phase = "idle" => clipboardSnapshot = "none")
    /\ (phase \in {"drawing", "completed", "failed"} => clipboardSnapshot /= "none")

\* 7. Live device connection indicator can only be true while an active drawing
\*    session (or wheel overlaid on one) holds an open Continuity Markup driver.
ConnectedStateConsistent ==
    deviceConnected =>
        /\ isMarkupActive
        /\ markupDriverOpen
        /\ (phase = "drawing" \/ (phase = "pickingOrigin" /\ phaseBeforeWheel = "drawing"))

=============================================================================
