const fs = require("fs");
const { parse } = require("flatted");

const raw = fs.readFileSync("/home/node/.n8n/row629.json", "utf8");
const data = parse(raw);

// Check if workflow is stored in executionData
console.log("Keys of data:", Object.keys(data));
console.log("Keys of executionData:", Object.keys(data.executionData || {}));

// Let's check workflowData
if (data.workflowData) {
  const codeNode = data.workflowData.nodes?.find(n => n.name === 'แปลงฟอร์แมตข้อความ');
  if (codeNode) {
    console.log("=== CODE NODE IN WORKFLOW DATA ===");
    console.log(codeNode.parameters.jsCode);
  }
}
