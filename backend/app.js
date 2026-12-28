const express = require('express'), bcrypt = require('bcryptjs'), jwt = require('jsonwebtoken');
const { randomUUID } = require('node:crypto');
const { GetCommand, PutCommand, ScanCommand, QueryCommand, TransactWriteCommand } = require('@aws-sdk/lib-dynamodb');
const { db, tables, ping } = require('./db');

const app = express();
app.use(express.json({ limit: '50kb' }));
const fail = (status, msg) => Object.assign(new Error(msg), { status });
const sign = u => ({ token: jwt.sign({ id: u.email, role: u.role }, process.env.JWT_SECRET, { expiresIn: '1d' }), name: u.name, role: u.role });
const auth = (role) => (req, res, next) => {
  try { req.user = jwt.verify((req.headers.authorization || '').slice(7), process.env.JWT_SECRET); }
  catch { throw fail(401, 'Please log in'); }
  if (role && req.user.role !== role) throw fail(403, 'Not allowed');
  next();
};
const getItem = async (TableName, Key) => (await db.send(new GetCommand({ TableName, Key, ConsistentRead: true }))).Item;

app.get('/api/health', async (req, res) => {
  const up = await ping().then(() => true, () => false);
  res.status(up ? 200 : 503).json({ status: up ? 'ok' : 'db down', version: process.env.APP_VERSION || 'dev' });
});

app.post('/api/register', async (req, res) => {
  const { name, email, password } = req.body || {};
  if (typeof email !== 'string' || !email || typeof password !== 'string' || password.length < 8) throw fail(400, 'Email and a password of 8+ characters are needed');
  const user = { email: email.toLowerCase(), name: String(name || email), password: await bcrypt.hash(password, 10), role: 'customer' };
  try {
    await db.send(new PutCommand({ TableName: tables.users, Item: user, ConditionExpression: 'attribute_not_exists(email)' }));
  } catch (e) {
    if (e.name === 'ConditionalCheckFailedException') throw fail(409, 'Email already registered');
    throw e;
  }
  res.status(201).json(sign(user));
});

app.post('/api/login', async (req, res) => {
  const { email, password } = req.body || {};
  const u = email && await getItem(tables.users, { email: String(email).toLowerCase() });
  if (!u || !await bcrypt.compare(String(password), u.password)) throw fail(401, 'Wrong email or password');
  res.json(sign(u));
});

app.get('/api/products', async (req, res) => {
  const q = String(req.query.q || '').toLowerCase();
  const all = [];
  let ExclusiveStartKey;
  do {
    const page = await db.send(new ScanCommand({ TableName: tables.products, ExclusiveStartKey }));
    all.push(...page.Items);
    ExclusiveStartKey = page.LastEvaluatedKey;
  } while (ExclusiveStartKey);
  res.json(all.filter(p => p.name.toLowerCase().includes(q)).slice(0, 100).map(({ id, ...p }) => ({ _id: id, ...p })));
});

app.post('/api/products', auth('admin'), async (req, res) => {
  const { name, category, price, stock = 0 } = req.body || {};
  if (typeof name !== 'string' || !name || !Number.isFinite(price) || price < 0 || !Number.isInteger(stock) || stock < 0) throw fail(400, 'Name, price and stock are needed');
  const item = { id: randomUUID(), name, category: String(category || ''), price, stock };
  await db.send(new PutCommand({ TableName: tables.products, Item: item }));
  res.status(201).json({ _id: item.id, ...item });
});

app.post('/api/orders', auth(), async (req, res) => {
  const { items, address } = req.body || {};
  if (!Array.isArray(items) || !items.length || !address) throw fail(400, 'Cart and address are needed');
  if (!items.every(i => i && typeof i.id === 'string' && i.id && Number.isInteger(i.qty) && i.qty > 0)) throw fail(400, 'Invalid cart');
  const cart = new Map(); // one transaction cannot touch the same item twice
  for (const { id, qty } of items) cart.set(id, (cart.get(id) || 0) + qty);
  if (cart.size > 50) throw fail(400, 'Too many items');

  const lines = [], writes = [];
  for (const [id, qty] of cart) {
    const p = await getItem(tables.products, { id });
    if (!p) throw fail(409, 'An item is no longer available');
    lines.push({ product: id, name: p.name, price: p.price, qty });
    writes.push({ Update: {
      TableName: tables.products, Key: { id },
      UpdateExpression: 'SET stock = stock - :qty',
      ConditionExpression: 'stock >= :qty AND price = :price',
      ExpressionAttributeValues: { ':qty': qty, ':price': p.price },
    } });
  }
  const createdAt = new Date().toISOString();
  const order = {
    userId: req.user.id, orderId: `${createdAt}#${randomUUID()}`, createdAt, status: 'placed',
    items: lines, total: lines.reduce((s, l) => s + l.price * l.qty, 0), address: String(address),
  };
  writes.push({ Put: { TableName: tables.orders, Item: order } });
  try {
    await db.send(new TransactWriteCommand({ TransactItems: writes }));
  } catch (e) {
    if (e.CancellationReasons?.some(r => r.Code === 'ConditionalCheckFailed')) throw fail(409, 'An item is out of stock or its price changed');
    throw e;
  }
  res.status(201).json(order);
});

app.get('/api/orders', auth(), async (req, res) => {
  const out = await db.send(new QueryCommand({
    TableName: tables.orders, KeyConditionExpression: 'userId = :u',
    ExpressionAttributeValues: { ':u': req.user.id }, ScanIndexForward: false, Limit: 50,
  }));
  res.json(out.Items);
});

app.use((err, req, res, next) => {
  if (!err.status) console.error(err);
  res.status(err.status || 500).json({ error: err.status ? err.message : 'Server error' });
});
module.exports = app;
