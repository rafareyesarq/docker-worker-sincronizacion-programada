const cron = require('node-cron');
const { syncDB } = require('./task/sync-db');

const task = cron.schedule('1-59/5 * * * * *', syncDB);

console.log('Inicio');

// Apagado ordenado: dentro de un contenedor este proceso es el PID 1 y,
// sin un manejador, ignora SIGTERM (docker stop) y SIGINT (Ctrl+C).
const shutdown = (signal) => {
    console.log(`${signal} recibido, deteniendo tareas...`);
    task.stop();
    process.exit(0);
};

process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
