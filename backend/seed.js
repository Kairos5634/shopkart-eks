const bcrypt = require('bcryptjs');
const { CreateTableCommand, waitUntilTableExists } = require('@aws-sdk/client-dynamodb');
const { PutCommand } = require('@aws-sdk/lib-dynamodb');
const { client, db, tables } = require('./db');

// Local only: on AWS, Terraform creates the tables.
async function createTable(TableName, keys) {
  try {
    await client.send(new CreateTableCommand({
      TableName, BillingMode: 'PAY_PER_REQUEST',
      AttributeDefinitions: keys.map(AttributeName => ({ AttributeName, AttributeType: 'S' })),
      KeySchema: keys.map((AttributeName, i) => ({ AttributeName, KeyType: i ? 'RANGE' : 'HASH' })),
    }));
  } catch (e) { if (e.name !== 'ResourceInUseException') throw e; }
  await waitUntilTableExists({ client, maxWaitTime: 30 }, { TableName });
}
const putIfNew = (TableName, Item, key) => db.send(new PutCommand({ TableName, Item, ConditionExpression: `attribute_not_exists(${key})` }))
  .catch(e => { if (e.name !== 'ConditionalCheckFailedException') throw e; });

(async () => {
  if (process.env.DYNAMODB_ENDPOINT) {
    await createTable(tables.users, ['email']);
    await createTable(tables.products, ['id']);
    await createTable(tables.orders, ['userId', 'orderId']);
  }
  const products = [
    ['Wireless mouse', 'Electronics', 599], ['Mechanical keyboard', 'Electronics', 2499], ['Steel bottle', 'Home', 399],
    ['Desk lamp', 'Home', 899], ['Backpack', 'Bags', 1299], ['Running shoes', 'Footwear', 1999],
  ];
  for (const [i, [name, category, price]] of products.entries())
    await putIfNew(tables.products, { id: `seed-${i + 1}`, name, category, price, stock: 25 }, 'id');
  const { ADMIN_EMAIL, ADMIN_PASSWORD } = process.env;
  if (ADMIN_EMAIL && ADMIN_PASSWORD) await putIfNew(tables.users,
    { email: ADMIN_EMAIL.toLowerCase(), name: 'Admin', role: 'admin', password: await bcrypt.hash(ADMIN_PASSWORD, 10) }, 'email');
  console.log('Seeded');
})().catch(e => { console.error(e); process.exit(1); });
