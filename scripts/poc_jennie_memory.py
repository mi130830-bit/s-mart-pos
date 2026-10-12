import os
import sys

try:
    from mem0 import Memory
except ImportError:
    print("âŒ à¹„à¸¡à¹ˆà¸žà¸šà¹„à¸¥à¸šà¸£à¸²à¸£à¸µ mem0ai")
    print("ðŸ‘‰ à¸à¸£à¸¸à¸“à¸²à¸•à¸´à¸”à¸•à¸±à¹‰à¸‡à¹‚à¸”à¸¢à¸£à¸±à¸™à¸„à¸³à¸ªà¸±à¹ˆà¸‡: pip install mem0ai qdrant-client")
    sys.exit(1)

# à¸à¸²à¸£à¸•à¸±à¹‰à¸‡à¸„à¹ˆà¸²à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¹„à¸›à¸¢à¸±à¸‡ Ollama à¸šà¸™à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ LXC 104
# à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸: à¸•à¹‰à¸­à¸‡à¸¡à¸±à¹ˆà¸™à¹ƒà¸ˆà¸§à¹ˆà¸²à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œà¹‚à¸«à¸¥à¸”à¹‚à¸¡à¹€à¸”à¸¥ qwen2.5:7b à¹à¸¥à¸° nomic-embed-text à¹„à¸§à¹‰à¹à¸¥à¹‰à¸§
config = {
    "llm": {
        "provider": "ollama",
        "config": {
            "model": "qwen2.5:7b",
            "temperature": 0.1,
            "max_tokens": 1500
        }
    },
    "embedder": {
        "provider": "ollama",
        "config": {
            "model": "nomic-embed-text",
            "embedding_dims": 768
        }
    },
    # à¹ƒà¸Šà¹‰ Qdrant (Local) à¹€à¸žà¸·à¹ˆà¸­à¹€à¸à¹‡à¸šà¸„à¸§à¸²à¸¡à¸ˆà¸³à¸¥à¸‡à¸”à¸´à¸ªà¸à¹Œ
    "vector_store": {
        "provider": "qdrant",
        "config": {
            "path": "./memory_db",
            "embedding_model_dims": 768
        }
    }
}

print("ðŸ§  à¹€à¸£à¸´à¹ˆà¸¡à¸•à¹‰à¸™à¸£à¸°à¸šà¸šà¸„à¸§à¸²à¸¡à¸ˆà¸³ (Mem0) à¸ªà¸³à¸«à¸£à¸±à¸šà¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ...")
try:
    # à¸ªà¸£à¹‰à¸²à¸‡ instance à¸‚à¸­à¸‡ Memory
    m = Memory.from_config(config)
    print("âœ… à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!")
except Exception as e:
    print(f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­: {e}")
    sys.exit(1)

def run_demo():
    user_id = "admin_miti"
    
    print("\n--- ðŸ“ 1. à¹‚à¸«à¸¥à¸”à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹€à¸”à¸´à¸¡à¸ˆà¸²à¸à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸„à¸§à¸²à¸¡à¸ˆà¸³ ---")
    # à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡ add à¸‹à¹‰à¸³ à¹€à¸žà¸£à¸²à¸°à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¹ƒà¸™ Qdrant à¹à¸¥à¹‰à¸§
    print("âœ… à¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§")
        
    print("\n--- ðŸ” 2. à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸„à¹‰à¸™à¸«à¸²à¸„à¸§à¸²à¸¡à¸ˆà¸³à¸—à¸µà¹ˆà¹€à¸à¸µà¹ˆà¸¢à¸§à¸‚à¹‰à¸­à¸‡ ---")
    query1 = "à¸‰à¸±à¸™à¸„à¸§à¸£à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢à¹ƒà¸«à¹‰à¸žà¸µà¹ˆà¸•à¸´à¸¢à¸±à¸‡à¹„à¸‡à¸”à¸µ?"
    print(f"à¸„à¸³à¸–à¸²à¸¡: {query1}")
    related_memories = m.search(query=query1, filters={"user_id": user_id})
    
    print("âœ¨ à¸„à¸§à¸²à¸¡à¸ˆà¸³à¸—à¸µà¹ˆà¸œà¸¸à¸”à¸‚à¸¶à¹‰à¸™à¸¡à¸²à¹ƒà¸™à¸«à¸±à¸§à¹€à¸ˆà¸™à¸™à¸µà¹ˆ:")
    mem_list = related_memories.get('results', []) if isinstance(related_memories, dict) else related_memories
    for mem in mem_list:
        if isinstance(mem, dict):
            print(f" - {mem.get('memory', mem)}")
        else:
            print(f" - {mem}")
        
    print("\n--- ðŸ—‘ï¸ 3. à¸”à¸¹à¸„à¸§à¸²à¸¡à¸ˆà¸³à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”à¸‚à¸­à¸‡à¸žà¸µà¹ˆà¸•à¸´ ---")
    all_memories = m.get_all(filters={"user_id": user_id})
    all_mem_list = all_memories.get('results', []) if isinstance(all_memories, dict) else all_memories
    for mem in all_mem_list:
        if isinstance(mem, dict):
            print(f" - [ID: {mem.get('id', 'N/A')}] {mem.get('memory', mem)}")
        else:
            print(f" - {mem}")

if __name__ == "__main__":
    run_demo()

