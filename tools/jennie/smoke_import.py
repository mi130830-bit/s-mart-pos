"""Import candidate modules with all outbound transports blocked."""
import importlib.util
from pathlib import Path
import sys
import tempfile
import types
from unittest.mock import Mock, patch

root = Path(__file__).parent / 'runtime'
live = Path('/opt/smartpos_ai')
sys.path[:0] = [str(root), str(live)]
fake_memory = types.ModuleType('mem0')
fake_memory.Memory = types.SimpleNamespace(from_config=lambda config: None)
sys.modules['mem0'] = fake_memory


def package(name):
    spec = importlib.util.spec_from_file_location(name, live / name / '__init__.py', submodule_search_locations=[str(root / name), str(live / name)])
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)


with patch('urllib.request.urlopen', side_effect=AssertionError('Unexpected network call')), patch('requests.sessions.Session.request', side_effect=AssertionError('Unexpected HTTP call')):
    package('core')
    import core.config
    core.config.get_db_connection = Mock(side_effect=AssertionError('Unexpected database access'))
    sys.modules['core'].get_db_connection = core.config.get_db_connection
    package('ai_engine')
    package('sql_engine')
    import telegram_ai_bot
    assert telegram_ai_bot.generate_sql_for_query.__module__ == 'sql_engine.sql_formatter'
    assert telegram_ai_bot.record_chat_turn.__module__ == 'ai_engine.conversation'
    print('Full bot import and legacy exports: OK. No HTTP or database calls.', flush=True)
