// Panels are described as plain data. When something happens the plugin sends a new description with update().
var clicks = 0, picked = 'nothing yet';

function view() {
  return {
    type: 'stack', axis: 'vertical', spacing: 6, children: [
      { type: 'text', text: 'Sidebar demo', style: 'title' },
      { type: 'button', id: 'count', title: 'Clicked ' + clicks + ' times' },
      { type: 'text', text: 'Picked: ' + picked, style: 'dim' },
      { type: 'separator' },
      { type: 'scroll', child: { type: 'stack', axis: 'vertical', spacing: 0, children: [
        { type: 'list', id: 'things', rows: [
          { id: 'a', title: 'First row', subtitle: 'with a subtitle' },
          { id: 'b', title: 'Second row', badge: '2' },
          { id: 'c', title: 'Third row' } ] },
        { type: 'tree', id: 'files', nodes: [
          { id: 'src', title: 'src', expanded: true, children: [
            { id: 'main', title: 'main.swift' }, { id: 'util', title: 'util.swift' } ] },
          { id: 'docs', title: 'docs', children: [{ id: 'readme', title: 'README.md' }] } ] }
      ] } }
    ]
  };
}

var side = n4m.ui.panel({
  id: 'demo', region: 'left', title: 'Demo', view: view(),
  onClick: function (node) { if (node === 'count') clicks++; else picked = node; side.update(view()); },
  onSelect: function (node) { picked = node; side.update(view()); }
});

var bottom = n4m.ui.panel({
  id: 'notes', region: 'bottom', title: 'Notes',
  view: { type: 'stack', children: [
    { type: 'text', text: 'A panel below the editor. Drag the line above it to resize.', style: 'dim' },
    { type: 'progress', value: 0.4 } ] }
});

var shown = true;
n4m.commands.register('sidebar.toggle', function () {
  shown = !shown;
  n4m.window.showRegion('left', shown);
  n4m.window.showRegion('bottom', shown);
});
