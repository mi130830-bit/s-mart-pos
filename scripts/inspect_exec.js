const fs = require("fs");
const { parse } = require("flatted");

const raw = fs.readFileSync("/home/node/.n8n/row629.json", "utf8");
const data = parse(raw);
const runData = data.resultData.runData;

console.log("Node names in execution:", Object.keys(runData));
for (const [name, runs] of Object.entries(runData)) {
  console.log("\n=== Node:", name);
  runs.forEach((r, idx) => {
    const main = r.data?.main || [];
    main.forEach((branch, bIdx) => {
      console.log(`  Branch ${bIdx}: items=${branch?.length}`);
      branch?.forEach((it, iIdx) => {
        console.log(`    [${iIdx}] channel=${it.json?.channel}, botToken=${it.json?.botToken?.substring(0,12)}, targetChatId=${it.json?.targetChatId}`);
        if (it.json?.text) {
          console.log(`         text=${it.json?.text?.substring(0,80).replace(/\n/g, ' ')}`);
        }
        if (it.json?.body) {
          console.log(`         body=${JSON.stringify(it.json?.body)}`);
        }
      });
    });
  });
}
