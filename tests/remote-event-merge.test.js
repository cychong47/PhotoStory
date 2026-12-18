const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const js = fs.readFileSync('folio/Services/RemoteWebPage.swift', 'utf8').split('<script>')[1].split('</script>')[0];
const elements = {};
function element() {
  return {
    children: [], disabled: false,
    append(...args) { this.children.push(...args); },
    replaceChildren() { this.children = []; },
    showModal() { this.open = true; },
    close() { this.open = false; },
    scrollIntoView() { this.scrolled = true; }
  };
}
const get = id => elements[id] ??= element();
const calls = [];
const context = {
  crypto: require('node:crypto').webcrypto, location: { pathname: '/photostory/' },
  sessionStorage: { setItem() {}, getItem() { return ''; } }, document: { getElementById: get, createElement: element },
  setTimeout, clearTimeout, setInterval() {}, AbortController,
  fetch: async (url, options) => {
    calls.push([url, options.body && JSON.parse(options.body)]);
    return { ok: true, json: async () => options.body ? {id:'merged'} : {events:[]} };
  }
};
vm.createContext(context);
vm.runInContext(js, context);
(async () => {
  const events = ['A','B','C'].map(id => ({id, name:id, photos:[]}));
  context.configureMerge(events);
  get('mergeOpen').onclick();
  const boxes = get('mergeChoices').children.map(row => row.children[0]);
  boxes[0].checked = true;
  boxes[0].onchange();
  assert.equal(get('mergeApply').disabled, true);
  boxes[2].checked = true;
  boxes[2].onchange();
  assert.equal(get('mergeApply').disabled, false);
  get('mergeName').value = 'My trip';
  get('mergeAll').checked = true;
  await get('mergeApply').onclick();
  assert.deepEqual(calls[0], ['/photostory/api/events/merge', {ids:['A','C'], name:'My trip', selectAll:true}]);
  assert.equal(calls[1][0], '/photostory/api/events');
  assert.equal(get('mergeDialog').open, false);
  assert.equal(get('event-merged').scrolled, true);
  console.log('Remote event merge passed');
})().catch(error => { console.error(error); process.exitCode = 1; });
