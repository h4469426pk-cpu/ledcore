const noble = require('@abandonware/noble');

const TARGET_ADDRESS = '02:00:00:00:00:04'.toLowerCase();
const TARGET_UUID = 'fff3';

const cmdInit = Buffer.from([0x7e, 0x07, 0x83, 0x16, 0x05, 0x1e, 0x02, 0xff, 0xef]);
const cmdOn = Buffer.from([0x7e, 0x04, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef]);
const trameDeBase = [0x7e, 0x05, 0x03, 0x01, 0x06, 0xff, 0xff, 0x00, 0xef];

let isBusy = false;

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

function fuzzerTousLesOctets() {
    if (isBusy) return;
    isBusy = true;
    let found = false;

    noble.on('stateChange', (state) => {
        if (state === 'poweredOn') noble.startScanning([], false);
    });

    noble.on('discover', (peripheral) => {
        if (peripheral.address === TARGET_ADDRESS && !found) {
            found = true;
            noble.stopScanning();

            peripheral.connect((error) => {
                if (error) return console.error("Erreur de connexion :", error);
                console.log("Connecté à la barre LED !");

                peripheral.discoverAllServicesAndCharacteristics(async (error, services, characteristics) => {
                    if (error) {
                        peripheral.disconnect();
                        return;
                    }

                    const writeChar = characteristics.find(c => c.uuid === TARGET_UUID);

                    if (!writeChar) {
                        console.log("Canal fff3 introuvable !");
                        peripheral.disconnect(() => process.exit(0));
                        return;
                    }

                    try {
                        console.log("-> Initialisation et Allumage...");
                        await new Promise(r => writeChar.write(cmdInit, false, r));
                        await sleep(500);
                        
                        await new Promise(r => writeChar.write(cmdOn, false, r));
                        await sleep(2000);

                        // Les indices des octets de données que l'on peut modifier sans faire planter la puce
                        const indicesATester = [4, 5, 6, 7];
                        const valeursATester = [0x01, 0x80]; // Valeur lente/faible, puis rapide/forte

                        for (let i = 0; i < indicesATester.length; i++) {
                            const index = indicesATester[i];
                            console.log(`\n========================================`);
                            console.log(`--- TEST DE L'OCTET À LA POSITION ${index} ---`);
                            console.log(`========================================`);

                            for (let v = 0; v < valeursATester.length; v++) {
                                const valeur = valeursATester[v];
                                
                                // On clone la trame de base pour ne pas l'écraser
                                let trameTest = [...trameDeBase];
                                trameTest[index] = valeur; // On injecte notre valeur
                                
                                const bufferCmd = Buffer.from(trameTest);
                                
                                // Affichage visuel de la trame pour repérer facilement le changement
                                const trameHex = trameTest.map(b => '0x' + b.toString(16).padStart(2, '0')).join(', ');
                                console.log(`Envoi : [${trameHex}]`);
                                
                                await new Promise(r => writeChar.write(bufferCmd, false, r));
                                
                                // On attend 5 secondes pour te laisser le temps de voir l'effet sur la barre
                                await sleep(5000);
                            }
                            
                            console.log("-> Remise de la trame à son état de base...");
                            await new Promise(r => writeChar.write(Buffer.from(trameDeBase), false, r));
                            await sleep(2000);
                        }

                        console.log("\nFin de l'analyse complète des octets.");
                    } catch (err) {
                        console.error("Erreur pendant le test :", err);
                    }

                    peripheral.disconnect(() => process.exit(0));
                });
            });
        }
    });

    if (noble.state === 'poweredOn') noble.startScanning([], false);
}

fuzzerTousLesOctets();