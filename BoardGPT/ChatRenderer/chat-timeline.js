(() => {
  "use strict";

  const timeline = document.querySelector("main");
  const paper = document.getElementById("paper");
  const notesLayer = document.getElementById("notes");
  const menu = document.querySelector("aside");
  const encoder = new TextEncoder();
  const copySources = new WeakMap();
  let entries = [];
  let previous = null;
  let focusedRequest = null;
  let focusedAnswerRequest = null;
  let choosingDiscussion = false;
  let menuAnchor = null;
  let systemEditMenuVisible = false;

  function post(body) {
    window.webkit.messageHandlers.boardGPT.postMessage(body);
    window.getSelection()?.removeAllRanges();
    closeMenu();
  }

  function closeMenu() {
    menu.hidden = true;
    choosingDiscussion = false;
    menuAnchor = null;
  }

  function button(label, action) {
    const control = document.createElement("button");
    control.type = "button";
    control.textContent = label;
    control.addEventListener("pointerdown", event => event.preventDefault());
    control.addEventListener("click", action);
    return control;
  }

  function positionMenu() {
    const rect = menuAnchor?.getBoundingClientRect();
    if (!rect || (!rect.width && !rect.height) || rect.bottom < 0 || rect.top > window.innerHeight) {
      menu.hidden = true;
      return;
    }
    menu.hidden = false;
    menu.style.left = Math.max(8, Math.min(rect.left, window.innerWidth - menu.offsetWidth - 8)) + "px";
    const above = rect.top - menu.offsetHeight - 6;
    const below = rect.bottom + (systemEditMenuVisible ? 16 : 6);
    const preferBelow = systemEditMenuVisible && menuAnchor instanceof Range && below + menu.offsetHeight < window.innerHeight;
    menu.style.top = Math.max(6, Math.min(above >= 6 && !preferBelow ? above : below,
      window.innerHeight - menu.offsetHeight - 6)) + "px";
  }

  window.setSystemEditMenuVisible = visible => {
    systemEditMenuVisible = visible;
    positionMenu();
  };

  window.hasTimelineSelectionMenu = () => menuAnchor instanceof Range && !menu.hidden;

  function showMenu(anchor, children) {
    menuAnchor = anchor;
    menu.replaceChildren(...children);
    positionMenu();
  }

  function sourceRange(source, anchor) {
    let byte = 0;
    let offset = 0;
    let start;
    for (const scalar of source) {
      if (byte === anchor.startByte) start = offset;
      if (byte === anchor.endByte) break;
      byte += encoder.encode(scalar).length;
      offset += scalar.length;
    }
    if (start === undefined || byte !== anchor.endByte || start >= offset) return null;
    return { start, end: offset };
  }

  function isCharacterBoundary(source, offset) {
    if (offset === 0 || offset === source.length) return true;
    const code = source.charCodeAt(offset);
    return code < 0xdc00 || code > 0xdfff;
  }

  function matchesRevision(anchor, message) {
    return anchor.messageId === message.id && anchor.revisionId === message.revisionId;
  }

  function touches(a, b) {
    return a.start < b.end && b.start < a.end;
  }

  function renderSource(source, marks, canOpenFiles) {
    const rich = window.BoardGPTRichText.renderRichText(source, marks);
    copySources.set(rich.root, { source, rich });
    if (canOpenFiles) enableFileLinks(rich.root);
    return rich;
  }

  function enableFileLinks(root) {
    for (const link of root.querySelectorAll(".chat-link[title]")) {
      const target = link.title;
      if (!target || /^(?:[a-z][a-z0-9+.-]*:|\/|#)/i.test(target)) continue;
      link.classList.add("chat-file-link");
      link.tabIndex = 0;
      link.setAttribute("role", "link");
      const open = () => {
        if (window.getSelection()?.isCollapsed !== false) post({ projectFile: target });
      };
      link.addEventListener("click", open);
      link.addEventListener("keydown", event => {
        if (event.key === "Enter") open();
      });
    }
  }

  function addMessage(message, archived, snapshot) {
    const article = document.createElement("article");
    article.dataset.role = message.role;
    article.dataset.messageId = message.id;
    const bubble = document.createElement("div");
    bubble.className = "message";
    const author = document.createElement("div");
    author.className = "author";
    author.textContent = archived ? "Saved revision" : message.role === "user" ? "You" : "Assistant";

    const links = snapshot.discussions
      .filter(discussion => matchesRevision(discussion.source, message))
      .map(discussion => ({ discussion, span: sourceRange(message.source, discussion.source) }))
      .filter(link => link.span);
    const focus = snapshot.focus && matchesRevision(snapshot.focus, message)
      ? sourceRange(message.source, snapshot.focus)
      : null;
    const marks = links.map(link => link.span);
    if (focus) marks.push(focus);
    const rich = renderSource(message.source, marks, snapshot.canOpenFiles);

    for (const mark of rich.root.querySelectorAll("mark")) {
      const span = rich.spanOf(mark);
      if (focus && touches(span, focus)) mark.dataset.focus = "";
      const linked = links.filter(link => touches(span, link.span));
      if (!snapshot.canDiscuss || !linked.length) continue;
      mark.tabIndex = 0;
      mark.setAttribute("role", "button");
      mark.setAttribute("aria-label", "Open discussion on " + mark.textContent.trim());
      const open = () => {
        if (linked.length === 1) {
          post({ discussionId: linked[0].discussion.id });
        } else {
          choosingDiscussion = true;
          showMenu(mark, linked.map(({ discussion }) =>
            button(discussion.title, () => post({ discussionId: discussion.id }))));
        }
      };
      mark.addEventListener("click", () => {
        if (window.getSelection()?.isCollapsed !== false) open();
      });
      mark.addEventListener("keydown", event => {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          open();
        }
      });
    }

    bubble.append(author);
    bubble.append(rich.root);
    if (message.imageId && !archived) {
      const open = button("View screenshot", () => post({ image: message.id }));
      open.className = "message-action";
      bubble.append(open);
    }
    if (!archived && snapshot.legacyReplySpacingIDs?.includes(message.id)) {
      const spacer = document.createElement("button");
      spacer.className = "message-action";
      spacer.style.visibility = "hidden";
      spacer.disabled = true;
      spacer.setAttribute("aria-hidden", "true");
      spacer.textContent = "\u00a0";
      bubble.append(spacer);
    }
    article.append(bubble);
    timeline.append(article);
    if (!archived && !snapshot.activeMessageIDs.includes(message.id)) entries.push({ message, rich });
    return article;
  }

  window.clearTimelineSelection = () => {
    window.getSelection()?.removeAllRanges();
    closeMenu();
  };

  function discussionSelection(range) {
    for (const { message, rich } of entries) {
      const span = rich.selection(range);
      if (!span || !message.source.slice(span.start, span.end).trim()) continue;
      if (![span.start, span.end].every(offset => isCharacterBoundary(message.source, offset))) continue;
      const startByte = encoder.encode(message.source.slice(0, span.start)).length;
      const endByte = encoder.encode(message.source.slice(0, span.end)).length;
      return { messageId: message.id, revisionId: message.revisionId, startByte, endByte };
    }
    return null;
  }

  function selectAll() {
    const range = document.createRange();
    range.selectNodeContents(timeline);
    const selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
  }

  function selectionChanged() {
    if (choosingDiscussion) return;
    const selection = window.getSelection();
    if (!selection?.rangeCount || selection.isCollapsed) {
      closeMenu();
      return;
    }
    const range = selection.getRangeAt(0);
    const text = selectedSource(range);
    if (!text.trim()) {
      closeMenu();
      return;
    }
    const actions = [];
    if (previous?.canAddQuote) actions.push(button("Add to chat", () => post({ quote: text })));
    actions.push(button("Copy", () => post({ copy: text })));
    const passage = previous?.canDiscuss && discussionSelection(range);
    if (passage) {
      const overlapping = previous.discussions.filter(({ source }) => matchesRevision(source, {
        id: passage.messageId, revisionId: passage.revisionId
      }) && source.startByte < passage.endByte && passage.startByte < source.endByte);
      const exact = overlapping.filter(({ source }) => source.startByte === passage.startByte && source.endByte === passage.endByte);
      const matches = exact.length ? exact : overlapping;
      if (!exact.length) actions.push(button("Ask in side chat", () => post({ startDiscussion: passage })));
      if (matches.length) actions.push(button("Open discussion", () => {
        if (matches.length === 1) post({ discussionId: matches[0].id });
        else {
          choosingDiscussion = true;
          showMenu(range, matches.map(discussion => button(discussion.title, () => post({ discussionId: discussion.id }))));
        }
      }));
    }
    actions.push(button("Select All", selectAll));
    showMenu(range, actions);
  }

  function selectedSource(range) {
    const selectedSources = [];
    for (const root of timeline.querySelectorAll(".chat-rich")) {
      const entry = copySources.get(root);
      if (!entry || !range.intersectsNode(root)) continue;
      const within = range.cloneRange();
      if (!root.contains(range.startContainer)) within.setStart(root, 0);
      if (!root.contains(range.endContainer)) within.setEnd(root, root.childNodes.length);
      const span = entry.rich.selection(within);
      if (!span || ![span.start, span.end].every(offset => isCharacterBoundary(entry.source, offset))) continue;
      selectedSources.push(entry.source.slice(span.start, span.end));
    }
    return selectedSources.join("\n\n");
  }

  function copySelection(event) {
    const selection = window.getSelection();
    if (!event.clipboardData || !selection?.rangeCount || selection.isCollapsed) return;
    const text = selectedSource(selection.getRangeAt(0));
    if (!text) return;
    event.clipboardData.setData("text/plain", text);
    event.preventDefault();
  }

  let paperWidth;
  let paperHeight = 0;
  let inkRight = 0;
  let inkBottom = 0;
  let scale = 1;
  let magnification = 1;
  let paperLeft = 0;
  let composerClearance = 0;
  let notebookLoaded = false;
  let lastMessageID;
  const placements = new Map();
  const notes = new Map();
  let editor = null;
  let canvasMode = "read";

  function notebookPost(body) {
    window.webkit?.messageHandlers?.boardGPT?.postMessage(body);
  }

  function saveChange(change) {
    notebookPost({ notebookChange: change });
  }

  function paperRect(element) {
    const origin = notesLayer.getBoundingClientRect();
    const rect = element.getBoundingClientRect();
    return {
      x: (rect.left - origin.left) / scale, y: (rect.top - origin.top) / scale,
      width: rect.width / scale, height: rect.height / scale
    };
  }

  function noteBottom() {
    let bottom = 0;
    for (const { box } of notes.values()) {
      const rect = paperRect(box);
      bottom = Math.max(bottom, rect.y + rect.height);
    }
    return bottom;
  }

  let hitFrame = null;
  function documentRect(element) {
    const rect = element.getBoundingClientRect();
    return [rect.left + scrollX, rect.top + scrollY, rect.width, rect.height];
  }

  function updateHitRects() {
    if (canvasMode !== "select" || hitFrame !== null) return;
    hitFrame = requestAnimationFrame(() => {
      hitFrame = null;
      if (canvasMode !== "select") return;
      const targets = [];
      // Notes are painted over the transcript. Hit-test their controls in the same order.
      for (const { note, box, controls, move, resize } of [...notes.values()].reverse()) {
        for (const control of controls.children) {
          const rect = documentRect(control);
          targets.push(control === move ? { rect, noteID: note.id } : { rect });
        }
        targets.push({ rect: documentRect(resize), noteID: note.id, resize: true });
        targets.push({ rect: documentRect(box), noteID: note.id });
      }
      for (const handle of timeline.querySelectorAll(".reply-handle")) {
        targets.push({ rect: documentRect(handle) });
      }
      notebookPost({ notebookHitTargets: targets });
    });
  }

  function setDrag(handle, capture, update, finish) {
    handle.classList.add("notebook-drag");
    let start;
    handle.addEventListener("pointerdown", event => {
      if (start || event.button !== 0) return;
      event.preventDefault();
      start = { id: event.pointerId, x: event.pageX, y: event.pageY, value: capture() };
      handle.setPointerCapture(event.pointerId);
    });
    function move(event) {
      update(start.value, (event.pageX - start.x) / scale, (event.pageY - start.y) / scale);
      sizePaper();
    }
    handle.addEventListener("pointermove", event => {
      if (start?.id === event.pointerId) move(event);
    });
    handle.addEventListener("pointerup", event => {
      if (start?.id !== event.pointerId) return;
      move(event);
      start = null;
      finish();
    });
    handle.addEventListener("lostpointercapture", event => {
      if (start?.id !== event.pointerId) return;
      update(start.value, 0, 0);
      start = null;
      sizePaper();
    });
  }

  function layoutNote({ note, box }) {
    const x = Math.max(-paperLeft / scale, note.x);
    Object.assign(box.style, { left: x + "px", top: note.y + "px", width: note.width + "px" });
  }

  let noteDrag = null;
  window.dragNotebookNote = (id, resize, phase, dx, dy) => {
    if (phase === "begin") {
      const entry = notes.get(id);
      if (!entry || canvasMode !== "select" || editor) return;
      const { x, y } = paperRect(entry.box);
      noteDrag = { entry, x, y, width: entry.note.width, paperWidth: paper.offsetWidth, paperHeight: paper.offsetHeight };
    }
    if (noteDrag?.entry.note.id !== id) return;
    const { entry, x, y, width } = noteDrag;
    const { note } = entry;
    if (phase !== "cancel") {
      if (resize) {
        note.width = Math.max(120, Math.min(760, width + dx / scale));
      } else {
        note.x = Math.max(-paperLeft / scale, x + dx / scale);
        note.y = Math.max(0, y + dy / scale);
      }
      layoutNote(entry);
    }
    if (phase === "end" || phase === "cancel") {
      // Save the last visible geometry if iPadOS interrupts a live drag.
      noteDrag = null;
      saveChange({ note });
    }
    sizePaper();
  };

  function renderNote({ note, preview }) {
    preview.replaceChildren(renderSource(note.source, [], false).root);
  }

  function closeEditor() {
    if (!editor) return;
    const { entry, inlineEditor, field, observer } = editor;
    editor = null;
    observer.disconnect();
    field.blur();
    notebookPost({ notebookEditing: false });
    inlineEditor.remove();
    entry.box.classList.remove("editing");
    if (!entry.note.source.trim()) {
      entry.box.remove();
      notes.delete(entry.note.id);
      saveChange({ deleteNote: entry.note.id });
    } else {
      renderNote(entry);
    }
    sizePaper();
  }

  function editNote(entry, caret = entry.note.source.length) {
    if (editor?.entry === entry) return;
    closeEditor();
    window.clearTimelineSelection();
    const inlineEditor = document.createElement("div");
    inlineEditor.className = "notebook-editor";
    const input = document.createElement("div");
    input.className = "note-input";
    const mirror = document.createElement("div");
    mirror.className = "note-input-mirror";
    mirror.setAttribute("aria-hidden", "true");
    const field = document.createElement("textarea");
    field.setAttribute("aria-label", "Note source");
    field.value = entry.note.source;
    field.rows = 1;
    field.maxLength = 20000;
    field.spellcheck = false;
    field.setAttribute("autocorrect", "off");
    field.placeholder = "Write a note";
    const actions = document.createElement("div");
    actions.className = "note-edit-actions notebook-control";
    // Preserve focus until the action runs. A click elsewhere closes the editor on blur.
    actions.addEventListener("pointerdown", event => event.preventDefault());
    actions.append(button("Done", closeEditor), button("Delete note", () => {
      entry.note.source = "";
      closeEditor();
    }));
    input.append(field, mirror);
    inlineEditor.append(input, actions);
    entry.box.classList.add("editing");
    entry.box.append(inlineEditor);
    // Update the scroll extent after the field has reflowed.
    const observer = new ResizeObserver(sizePaper);
    observer.observe(entry.box);
    editor = { entry, inlineEditor, field, observer };
    notebookPost({ notebookEditing: true });
    function fitField() {
      // The trailing space gives the caret a row after a final line break.
      mirror.textContent = field.value + " ";
    }
    field.addEventListener("input", () => {
      entry.note.source = field.value;
      fitField();
      saveChange({ note: entry.note });
    });
    field.addEventListener("keydown", event => {
      if (event.key === "Escape" && !event.isComposing) {
        event.preventDefault();
        closeEditor();
      }
    });
    field.addEventListener("blur", () => {
      if (editor?.field === field) closeEditor();
    });
    fitField();
    field.setSelectionRange(caret, caret);
    field.focus();
    sizePaper();
  }

  function addNote(note) {
    const box = document.createElement("section");
    box.className = "notebook-note";
    box.setAttribute("aria-label", "Notebook note");
    const preview = document.createElement("div");
    preview.className = "note-preview";
    if (note.source) preview.append(renderSource(note.source, [], false).root);
    const controls = document.createElement("div");
    controls.className = "note-tools notebook-control";
    const move = dragButton("Move note");
    move.className = "note-move";
    const resize = dragButton("Resize note");
    resize.className = "note-resize notebook-control";
    resize.setAttribute("aria-label", "Resize note");
    resize.textContent = "↔";
    const entry = { note, box, preview, controls, move, resize };
    controls.append(move, button("Edit note", () => editNote(entry)), button("Ask about note", () => {
      if (!note.source.trim()) return;
      notebookPost({ askAboutNote: note.id });
    }));
    box.append(preview, controls, resize);
    box.addEventListener("click", event => {
      if (canvasMode !== "text" || editor?.entry === entry || event.target.closest("button")) return;
      const range = document.caretRangeFromPoint(event.clientX, event.clientY);
      const node = range?.startContainer;
      const rich = copySources.get(preview.firstElementChild)?.rich;
      const span = node?.nodeType === Node.TEXT_NODE ? rich?.spanOf(node.parentElement) : null;
      editNote(entry, span ? Math.min(span.end, span.start + range.startOffset) : undefined);
    });
    layoutNote(entry);
    notes.set(note.id, entry);
    notesLayer.append(box);
    return entry;
  }

  paper.addEventListener("click", event => {
    if (!notebookLoaded || canvasMode !== "text" || event.target.closest("button, a, [role=button], .notebook-note")) return;
    const origin = notesLayer.getBoundingClientRect();
    const viewport = document.documentElement.clientWidth;
    const width = Math.max(120, Math.min(640, (viewport - 32) / scale));
    const x = Math.max(8, Math.min(event.clientX, viewport - width * scale - 8));
    const note = {
      id: crypto.randomUUID(), source: "",
      x: (x - origin.left) / scale, y: Math.max(0, (event.clientY - origin.top) / scale), width
    };
    editNote(addNote(note));
  });

  window.loadNotebook = state => {
    closeEditor();
    notes.clear();
    notesLayer.replaceChildren();
    for (const note of state.notes) addNote(note);
    placements.clear();
    for (const [id, placement] of Object.entries(state.replies)) placements.set(id, placement);
    lastMessageID = state.lastMessageID;
    notebookLoaded = true;
    sizePaper();
  };
  window.setNotebookCapture = shown => {
    if (shown && editor) renderNote(editor.entry);
    document.body.classList.toggle("notebook-capture", shown);
  };
  window.setNotebookMode = mode => {
    if (canvasMode === mode) return;
    closeEditor();
    canvasMode = mode;
    document.body.dataset.notebookMode = mode;
    window.clearTimelineSelection();
    updateHitRects();
  };

  function dragButton(label) {
    const handle = document.createElement("button");
    handle.textContent = label;
    return handle;
  }

  function arrangeMessage(article, message, incoming, occupiedBottom) {
    const { id, role } = message;
    let placement = placements.get(id);
    if (!placement) {
      const minimumTop = incoming && occupiedBottom > 0 && occupiedBottom > paperRect(article).y - 24
        ? Math.ceil(occupiedBottom + 24) : 0;
      placement = { minimumTop, dx: 0, dy: 0 };
      if (minimumTop) {
        placements.set(id, placement);
        saveChange({ messageID: id, placement });
      }
    }
    const gap = placement.minimumTop > 0 ? Math.max(0, placement.minimumTop - paperRect(article).y) : 0;
    if (gap > 0) {
      const space = document.createElement("div");
      space.style.height = gap + "px";
      article.before(space);
    }
    if (role !== "assistant") return 0;
    article.style.position = "relative";
    const move = dragButton("Move reply");
    move.className = "reply-handle notebook-control";
    article.append(move);
    function positionReply() {
      const moved = placement.dx !== 0 || placement.dy !== 0;
      article.classList.toggle("moved-reply", moved);
      article.style.translate = moved ? `${placement.dx}px ${placement.dy}px` : "";
    }
    positionReply();
    setDrag(move, () => {
      const rect = paperRect(article);
      return { ...placement, left: rect.x - placement.dx, top: rect.y - placement.dy };
    }, (start, dx, dy) => {
      placement.dx = Math.max(-start.left - paperLeft / scale, start.dx + dx);
      placement.dy = Math.max(-start.top, start.dy + dy);
      positionReply();
    }, () => {
      placements.set(id, placement);
      saveChange({ messageID: id, placement });
    });
    return placement.dy > 0 ? paperRect(article).y + article.offsetHeight : 0;
  }

  window.setComposerClearance = height => { composerClearance = height; };
  function sizePaper() {
    if (!paperWidth) return;
    let right = inkRight;
    let bottom = Math.max(paperHeight, inkBottom, timeline.offsetHeight);
    for (const { note, box, controls } of notes.values()) {
      right = Math.max(right, Math.max(-paperLeft / scale, note.x) + Math.max(note.width, controls.offsetWidth) + 22);
      bottom = Math.max(bottom, note.y + box.offsetHeight + controls.offsetHeight + 22);
    }
    for (const article of timeline.querySelectorAll(".moved-reply")) {
      const rect = paperRect(article);
      right = Math.max(right, rect.x + rect.width);
      bottom = Math.max(bottom, rect.y + rect.height + 16);
    }
    const viewport = document.documentElement.clientWidth;
    // Keep the viewport from shifting under the pointer when moving its outermost note inward.
    paper.style.width = Math.ceil(Math.max(viewport, viewport * magnification,
      paperLeft + right * scale, noteDrag?.paperWidth ?? 0)) + "px";
    paper.style.height = Math.ceil(Math.max(window.innerHeight, bottom * scale, noteDrag?.paperHeight ?? 0)) + "px";
    updateHitRects();
  }

  function fitPage() {
    if (!paperWidth) return;
    const viewportWidth = document.documentElement.clientWidth;
    if (!viewportWidth) return;
    const fit = Math.min(1, viewportWidth / paperWidth);
    paperLeft = Math.max(0, (viewportWidth - paperWidth) / 2) * magnification;
    scale = fit * magnification;
    timeline.style.width = paperWidth + "px";
    // A transform scales every glyph and the selection geometry on older WebKit versions.
    timeline.style.transform = notesLayer.style.transform = `translateX(${paperLeft}px) scale(${scale})`;
    for (const entry of notes.values()) layoutNote(entry);
    timeline.style.minHeight = window.innerHeight / fit + "px";
    sizePaper();
  }

  window.addEventListener("resize", fitPage);
  new ResizeObserver(sizePaper).observe(timeline);

  window.setBoardPaperHeight = (height, revealFrom, right = 0, bottom = 0) => {
    paperHeight = height;
    inkRight = right;
    inkBottom = bottom;
    fitPage();
    if (revealFrom !== null) window.scrollTo(window.scrollX, revealFrom * scale);
  };

  window.setBoardZoom = (zoom, x, y) => {
    magnification = zoom;
    fitPage();
    window.scrollTo(x, y);
    positionMenu();
  };

  function messageBottom() {
    return timeline.lastElementChild ? timeline.lastElementChild.getBoundingClientRect().bottom + window.scrollY : 0;
  }

  function updateStreamingMessage(snapshot, latest, previousLatest) {
    if (!latest || latest.id !== previousLatest?.id || latest.source === previousLatest.source
        || !snapshot.activeMessageIDs.includes(latest.id)
        || latest.revisionId !== previousLatest.revisionId
        || timeline.lastElementChild?.dataset.messageId !== latest.id
        || snapshot.messages.length !== previous.messages.length) return false;
    const { messages, ...settings } = snapshot;
    const { messages: previousMessages, ...previousSettings } = previous;
    if (JSON.stringify(settings) !== JSON.stringify(previousSettings)
        || !messages.slice(0, -1).every((message, index) =>
          JSON.stringify(message) === JSON.stringify(previousMessages[index]))) return false;
    const body = timeline.lastElementChild.querySelector(".chat-rich");
    if (!body) return false;
    body.replaceWith(renderSource(latest.source, [], snapshot.canOpenFiles).root);
    return true;
  }

  let pendingRender = 0;
  let latexFonts;
  window.renderTimeline = async (snapshot, width) => {
    const render = ++pendingRender;
    document.documentElement.classList.toggle("latex-chat", Boolean(snapshot.latexTypography));
    if (snapshot.latexTypography) {
      latexFonts ??= Promise.allSettled(
        ["normal 400", "italic 400", "normal 700", "italic 700"]
          .map(style => document.fonts.load(style + ' 19px "Latin Modern Roman"'))
      );
      await latexFonts;
      if (render !== pendingRender) return;
    }
    paperWidth = width;
    fitPage();
    const oldTop = window.scrollY;
    const bottom = messageBottom();
    const readingHeight = Math.max(1, window.innerHeight - composerClearance);
    const nearBottom = !previous || bottom - readingHeight - oldTop < 80;
    const latest = snapshot.messages.at(-1);
    const previousLatest = previous?.messages.at(-1);
    const latestMessageChanged = latest?.id !== previousLatest?.id || latest?.source !== previousLatest?.source;
    if (updateStreamingMessage(snapshot, latest, previousLatest)) {
      previous = snapshot;
      sizePaper();
      if (nearBottom && !editor && window.getSelection()?.isCollapsed !== false) {
        return Math.max(0, messageBottom() - readingHeight);
      }
      return;
    }
    const anchored = snapshot.archivedMessage;
    const archived = anchored && !snapshot.messages.some(message => message.revisionId === anchored.revisionId) ? anchored : null;
    window.clearTimelineSelection();
    timeline.replaceChildren();
    entries = [];
    if (!snapshot.source && !snapshot.messages.length) {
      const empty = document.createElement("p");
      empty.className = "empty";
      empty.textContent = "Start a conversation";
      timeline.append(empty);
    }
    if (snapshot.source) {
      const quote = document.createElement("blockquote");
      quote.className = "discussion-source";
      quote.append(renderSource(snapshot.source.quote, [], snapshot.canOpenFiles).root);
      quote.append(button("View source", () => post({ viewSource: true })));
      timeline.append(quote);
    }
    const priorIDs = new Set(previous?.messages.map(({ id }) => id));
    const checkpoint = lastMessageID ? snapshot.messages.findIndex(({ id }) => id === lastMessageID) : -1;
    let occupiedBottom = Math.max(inkBottom, noteBottom());
    for (const [index, message] of snapshot.messages.entries()) {
      const article = addMessage(message, false, snapshot);
      if (notebookLoaded) {
        const incoming = previous ? !priorIDs.has(message.id) : checkpoint >= 0 && index > checkpoint;
        // Space only new messages. Historical handwriting keeps its original registration.
        occupiedBottom = Math.max(occupiedBottom, arrangeMessage(article, message, incoming, occupiedBottom));
      }
    }
    if (archived) addMessage(archived, true, snapshot);
    if (notebookLoaded && latest && latest.id !== lastMessageID) {
      lastMessageID = latest.id;
      saveChange({ lastMessageID });
    }
    sizePaper();
    previous = snapshot;
    const target = timeline.querySelector("mark[data-focus]");
    const answer = snapshot.answerFocus;
    const answerTarget = answer && focusedAnswerRequest !== answer.request
      && timeline.querySelector(`article[data-message-id="${CSS.escape(answer.messageID)}"]`);
    if (answerTarget) {
      focusedAnswerRequest = answer.request;
      answerTarget.scrollIntoView({ block: "start" });
    } else if (target && focusedRequest !== snapshot.focusRequest) {
      focusedRequest = snapshot.focusRequest;
      target.scrollIntoView({ block: "center" });
    } else if (!snapshot.focus && nearBottom && latestMessageChanged && !editor) {
      return Math.max(0, messageBottom() - readingHeight);
    } else {
      window.scrollTo(window.scrollX, oldTop);
    }
  };

  document.addEventListener("selectionchange", selectionChanged);
  document.addEventListener("copy", copySelection);
  window.addEventListener("scroll", positionMenu, { passive: true });
  window.addEventListener("scroll", () => { if (editor) updateHitRects(); }, { passive: true });
  window.addEventListener("resize", positionMenu);
  document.addEventListener("pointerdown", event => {
    if (choosingDiscussion && !menu.contains(event.target)) closeMenu();
  });
})();
