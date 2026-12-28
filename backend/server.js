const app = require('./app');
const { JWT_SECRET, PORT = 5000 } = process.env;
if (!JWT_SECRET) { console.error('Set JWT_SECRET'); process.exit(1); }
const server = app.listen(PORT, () => console.log('API on ' + PORT));
process.on('SIGTERM', () => server.close(() => process.exit(0)));
