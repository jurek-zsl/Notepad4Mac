// A command has to be registered with the same id the manifest declares.
n4m.commands.register('hello.say', function () {
  var doc = n4m.documents.current();
  var words = doc ? doc.text.split(/\s+/).filter(Boolean).length : 0;
  n4m.ui.toast('Hello! This document has ' + words + ' words.');
});
