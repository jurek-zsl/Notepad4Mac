// Shows "123 / 500 words" in the status bar and keeps it up to date while you type.
function countWords(text) {
  var m = text.match(/\S+/g);
  return m ? m.length : 0;
}

function refresh() {
  var doc = n4m.documents.current();
  if (!doc) return;
  var goal = n4m.settings.get('goal');
  var words = countWords(doc.text);
  n4m.ui.statusItem('wordgoal.status', {
    text: words + ' / ' + goal + ' words',
    tooltip: words >= goal ? 'Goal reached' : (goal - words) + ' to go. Click to change the goal.',
    onClick: function () { n4m.commands.execute('wordgoal.set'); }
  });
}

n4m.commands.register('wordgoal.set', function () {
  n4m.ui.prompt('Word goal', 'For example 500', String(n4m.settings.get('goal'))).then(function (answer) {
    var n = parseInt(answer, 10);
    if (n > 0) { n4m.settings.set('goal', n); refresh(); }
  });
});

n4m.documents.on('change', refresh);
n4m.documents.on('activate', refresh);
n4m.settings.on('change', refresh);
refresh();
