const { syncDB } = require('../../task/sync-db');

describe('Pruebas en Sync-DB', () => {

    test('debe ejecutar el proceso 2 veces', () => {
        syncDB();
        const times = syncDB();
        console.log('se llamó', times);

        expect(times).toBe(2);
    });

});
