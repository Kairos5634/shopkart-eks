const { DynamoDBClient, DescribeTableCommand } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient } = require('@aws-sdk/lib-dynamodb');

// DYNAMODB_ENDPOINT is set only for local runs. On AWS the SDK finds the region and IAM role itself.
const client = new DynamoDBClient(process.env.DYNAMODB_ENDPOINT ? { endpoint: process.env.DYNAMODB_ENDPOINT } : {});
const prefix = process.env.TABLE_PREFIX || 'shopkart-local';
const tables = { users: `${prefix}-users`, products: `${prefix}-products`, orders: `${prefix}-orders` };

module.exports = {
  client,
  db: DynamoDBDocumentClient.from(client),
  tables,
  ping: () => client.send(new DescribeTableCommand({ TableName: tables.products }), { abortSignal: AbortSignal.timeout(2000) }),
};
