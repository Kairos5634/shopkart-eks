const $ = id => document.getElementById(id);
let cart = [], session = JSON.parse(localStorage.getItem('session') || 'null');
async function api(path, body) {
  const headers = { 'Content-Type': 'application/json' };
  if (session) headers.Authorization = 'Bearer ' + session.token;
  const r = await fetch('/api' + path, { method: body ? 'POST' : 'GET', headers, body: body && JSON.stringify(body) });
  const data = await r.json().catch(() => ({}));
  if (!r.ok) { $('msg').textContent = data.error || 'Request failed'; throw new Error(data.error); }
  return data;
}
const el = (tag, text, cls) => Object.assign(document.createElement(tag), { textContent: text, className: cls || '' });
async function products() {
  const list = await api('/products?q=' + encodeURIComponent($('q').value));
  $('products').replaceChildren(...list.map(p => {
    const card = el('div', '', 'card'), b = el('button', 'Add to cart');
    b.disabled = !p.stock;
    b.onclick = () => { const i = cart.find(x => x.id === p._id); i ? i.qty++ : cart.push({ id: p._id, name: p.name, price: p.price, qty: 1 }); drawCart(); };
    card.append(el('h2', p.name), el('p', `₹${p.price}, ${p.stock} in stock`), b);
    return card;
  }));
}
function drawCart() {
  $('cart').replaceChildren(...cart.map(i => el('p', `${i.name} × ${i.qty} = ₹${i.price * i.qty}`)),
    el('strong', 'Total ₹' + cart.reduce((s, i) => s + i.price * i.qty, 0)));
}
async function account() {
  $('who').textContent = session ? session.name : 'Guest';
  $('admin').hidden = session?.role !== 'admin';
  const list = session ? await api('/orders') : [];
  $('orders').replaceChildren(...list.map(o => el('p', `₹${o.total}, ${o.status}, ${new Date(o.createdAt).toLocaleDateString()}`)));
}
function setSession(s) { session = s; s ? localStorage.setItem('session', JSON.stringify(s)) : localStorage.removeItem('session'); account(); }
for (const kind of ['login', 'register']) $(kind).onclick = async () => { setSession(await api('/' + kind, { email: $('email').value, password: $('password').value })); $('msg').textContent = 'Logged in'; };
$('logout').onclick = () => setSession(null);
$('buy').onclick = async () => { await api('/orders', { items: cart, address: $('address').value }); cart = []; drawCart(); products(); account(); $('msg').textContent = 'Order placed'; };
$('add').onclick = async () => { await api('/products', { name: $('pname').value, price: +$('pprice').value, stock: +$('pstock').value }); products(); };
$('q').oninput = products;
products(); drawCart(); account().catch(() => setSession(null));
