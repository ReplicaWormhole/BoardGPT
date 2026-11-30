(() => {
  "use strict";

  const timeline = document.querySelector("main");
  const paper = document.getElementById("paper");
  const menu = document.querySelector("aside");
  const encoder = new TextEncoder();
  const copySources = new WeakMap();
  let entries = [];
  let previous = null;
  let focusedRequest = null;
  let focusedAnswerRequest = null;
  let choosingDiscussion = false;
  let reportedSelection = null;

  function post(body) {
    window.webkit.messageHandlers.boardGPT.postMessage(body);
    window.getSelection()?.removeAllRanges();
    closeMenu();
  }

  function closeMenu() {
    menu.hidden = true;
    choosingDiscussion = false;
  }

  function button(label, action) {
    const control = document.createElement("button");
    control.type = "button";
    control.textContent = label;
    control.addEventListener("pointerdown", event => event.preventDefault());
    control.addEventListener("click", action);
    return control;
  }

  function showMenu(rect, children) {
    menu.replaceChildren(...children);
    menu.hidden = false;
    menu.style.left = Math.max(8, Math.min(rect.left, window.innerWidth - menu.offsetWidth - 8)) + "px";
    const roomBelow = window.innerHeight - rect.bottom;
    menu.style.top = window.scrollY + (roomBelow >= menu.offsetHeight + 10
      ? rect.bottom + 6
      : Math.max(6, rect.top - menu.offsetHeight - 6)) + "px";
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
          showMenu(mark.getBoundingClientRect(), linked.map(({ discussion }) =>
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
    if (!archived && snapshot.legacyReplySpacingIDs.includes(message.id)) {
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
  }

  function reportSelection(selection) {
    const key = selection ? JSON.stringify(selection) : null;
    if (key === reportedSelection) return;
    reportedSelection = key;
    window.webkit.messageHandlers.boardGPT.postMessage({ selection });
  }

  window.clearTimelineSelection = () => {
    window.getSelection()?.removeAllRanges();
    reportSelection(null);
    closeMenu();
  };

  function selectionChanged() {
    if (choosingDiscussion) return;
    const selection = window.getSelection();
    if (!previous?.canDiscuss || !selection?.rangeCount || selection.isCollapsed) {
      reportSelection(null);
      return;
    }
    const range = selection.getRangeAt(0);
    for (const { message, rich } of entries) {
      const span = rich.selection(range);
      if (!span || !message.source.slice(span.start, span.end).trim()) continue;
      if (![span.start, span.end].every(offset => isCharacterBoundary(message.source, offset))) continue;
      const rect = range.getBoundingClientRect();
      if (!rect.width || !rect.height) break;
      const startByte = encoder.encode(message.source.slice(0, span.start)).length;
      const endByte = encoder.encode(message.source.slice(0, span.end)).length;
      reportSelection({ messageId: message.id, revisionId: message.revisionId, startByte, endByte });
      return;
    }
    reportSelection(null);
  }

  function copySelection(event) {
    const selection = window.getSelection();
    if (!event.clipboardData || !selection?.rangeCount || selection.isCollapsed) return;
    const range = selection.getRangeAt(0);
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
    if (!selectedSources.length) return;
    event.clipboardData.setData("text/plain", selectedSources.join("\n\n"));
    event.preventDefault();
  }

  let paperWidth;
  let paperHeight = 0;
  let inkRight = 0;
  let inkBottom = 0;
  let scale = 1;
  let magnification = 1;
  function sizePaper() {
    if (!paperWidth) return;
    paper.style.height = Math.ceil(Math.max(window.innerHeight, Math.max(paperHeight, inkBottom, timeline.offsetHeight) * scale)) + "px";
  }

  function fitPage() {
    if (!paperWidth) return;
    const viewportWidth = document.documentElement.clientWidth;
    if (!viewportWidth) return;
    const fit = Math.min(1, viewportWidth / paperWidth);
    const left = Math.max(0, (viewportWidth - paperWidth) / 2) * magnification;
    scale = fit * magnification;
    timeline.style.width = paperWidth + "px";
    // A transform scales every glyph and the selection geometry on older WebKit versions.
    timeline.style.transform = `translateX(${left}px) scale(${scale})`;
    timeline.style.minHeight = window.innerHeight / fit + "px";
    paper.style.width = Math.ceil(Math.max(viewportWidth, viewportWidth * magnification, left + inkRight * scale)) + "px";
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
  };

  function messageBottom() {
    return timeline.getBoundingClientRect().bottom + window.scrollY;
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
    document.documentElement.classList.toggle("latex-chat", snapshot.latexTypography);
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
    const nearBottom = oldTop < bottom && bottom - window.innerHeight - oldTop < 80;
    const latest = snapshot.messages.at(-1);
    const previousLatest = previous?.messages.at(-1);
    const latestMessageChanged = latest?.id !== previousLatest?.id || latest?.source !== previousLatest?.source;
    if (updateStreamingMessage(snapshot, latest, previousLatest)) {
      previous = snapshot;
      sizePaper();
      if (nearBottom && window.getSelection()?.isCollapsed !== false) {
        window.scrollTo(window.scrollX, messageBottom() - window.innerHeight);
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
    for (const message of snapshot.messages) addMessage(message, false, snapshot);
    if (archived) addMessage(archived, true, snapshot);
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
    } else if (!snapshot.focus && nearBottom && latestMessageChanged) {
      window.scrollTo(window.scrollX, messageBottom() - window.innerHeight);
    } else {
      window.scrollTo(window.scrollX, oldTop);
    }
  };

  document.addEventListener("selectionchange", selectionChanged);
  document.addEventListener("copy", copySelection);
  document.addEventListener("pointerdown", event => {
    if (choosingDiscussion && !menu.contains(event.target)) closeMenu();
  });
})();
