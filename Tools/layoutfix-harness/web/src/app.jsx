// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 FixDock contributors

import { useMemo, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { createEditor, Editor, Node, Transforms } from 'slate';
import { withHistory } from 'slate-history';
import { Editable, ReactEditor, Slate, withReact } from 'slate-react';

const FIELD_IDS = ['textarea', 'contenteditable', 'slate'];

function emptyDoc() {
  return [{ type: 'paragraph', children: [{ text: '' }] }];
}

function modelText(editor) {
  return editor.children.map((node) => Node.string(node)).join('\n');
}

function domText(node) {
  return node ? node.textContent || '' : '';
}

function App() {
  const logs = useRef({ textarea: [], contenteditable: [], slate: [] });
  const textareaRef = useRef(null);
  const editableRef = useRef(null);
  const slateRef = useRef(null);
  const editor = useMemo(() => withHistory(withReact(createEditor())), []);
  const initial = useMemo(() => emptyDoc(), []);
  const [, setTick] = useState(0);
  const api = useRef(null);

  function snapshot(id) {
    if (id === 'textarea') {
      const text = textareaRef.current ? textareaRef.current.value : '';
      return { text, dom: text };
    }
    if (id === 'contenteditable') {
      const text = domText(editableRef.current);
      return { text, dom: text };
    }
    return { text: modelText(editor), dom: domText(slateRef.current) };
  }

  function push(id, type, fields) {
    const event = { t: performance.now(), type, text: '', dom: '', ...fields };
    logs.current[id].push(event);
    const fill = () => {
      const snap = snapshot(id);
      event.text = snap.text;
      event.dom = snap.dom;
    };
    fill();
    setTimeout(fill, 0);
  }

  function onKey(id, event) {
    push(id, event.type, {
      key: event.key,
      code: event.code,
      keyCode: event.keyCode,
      isComposing: event.isComposing,
    });
  }

  function onBeforeInput(id, event) {
    push(id, 'beforeinput', { inputType: event.inputType, data: event.data });
  }

  function onInput(id, event) {
    push(id, 'input', { inputType: event.inputType, data: event.data });
  }

  function onComposition(id, event) {
    push(id, event.type, { data: event.data });
  }

  function resetSlate() {
    Editor.withoutNormalizing(editor, () => {
      while (editor.children.length > 0) {
        Transforms.removeNodes(editor, { at: [0] });
      }
      Transforms.insertNodes(editor, emptyDoc()[0], { at: [0] });
    });
    Editor.normalize(editor, { force: true });
    if (editor.history) {
      editor.history.undos = [];
      editor.history.redos = [];
    }
    Transforms.select(editor, Editor.start(editor, []));
    setTick((n) => n + 1);
  }

  function reset(id) {
    if (id === 'textarea' && textareaRef.current) textareaRef.current.value = '';
    if (id === 'contenteditable' && editableRef.current) editableRef.current.textContent = '';
    if (id === 'slate') resetSlate();
    if (!FIELD_IDS.includes(id)) return { ok: false, error: 'unknown field' };
    logs.current[id] = [];
    return { ok: true };
  }

  function focus(id) {
    if (id === 'slate') {
      const node = document.getElementById('slate');
      if (node) node.focus();
      ReactEditor.focus(editor);
      return { ok: true };
    }
    const node = document.getElementById(id);
    if (!node) return { ok: false, error: 'unknown field' };
    node.focus();
    return { ok: true };
  }

  function collect() {
    const fields = {};
    for (const id of FIELD_IDS) {
      const snap = snapshot(id);
      fields[id] = { text: snap.text, dom: snap.dom, events: logs.current[id] };
    }
    return { app: 'web', pid: null, fields };
  }

  api.current = { reset, focus, collect };
  if (!window.__probeBound && window.probe) {
    window.__probeBound = true;
    window.probe.onCommand((command) => {
      if (command.name === 'state') return api.current.collect();
      if (command.name === 'reset') return api.current.reset(command.field);
      if (command.name === 'focus') return api.current.focus(command.field);
      return { ok: false, error: 'unknown command' };
    });
    window.probe.ready();
  }

  const keyProps = (id) => ({
    onKeyDown: (event) => onKey(id, event.nativeEvent),
    onKeyUp: (event) => onKey(id, event.nativeEvent),
    onBeforeInput: (event) => onBeforeInput(id, event.nativeEvent),
    onInput: (event) => onInput(id, event.nativeEvent),
    onCompositionStart: (event) => onComposition(id, event.nativeEvent),
    onCompositionUpdate: (event) => onComposition(id, event.nativeEvent),
    onCompositionEnd: (event) => onComposition(id, event.nativeEvent),
  });

  return (
    <div>
      <label htmlFor="textarea">textarea</label>
      <textarea id="textarea" ref={textareaRef} spellCheck={false} autoCapitalize="off" autoCorrect="off" {...keyProps('textarea')} />
      <label htmlFor="contenteditable">contenteditable</label>
      <div id="contenteditable" ref={editableRef} contentEditable spellCheck={false} {...keyProps('contenteditable')} />
      <label htmlFor="slate">slate</label>
      <Slate editor={editor} initialValue={initial} onChange={() => setTick((n) => n + 1)}>
        <Editable id="slate" ref={slateRef} spellCheck={false} {...keyProps('slate')} />
      </Slate>
    </div>
  );
}

const root = createRoot(document.getElementById('root'));
root.render(<App />);
