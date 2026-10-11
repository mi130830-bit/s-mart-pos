"""Find referenced module globals missing from mechanically extracted files."""
import builtins
from pathlib import Path
import symtable

for path in (Path(__file__).parent / 'runtime').rglob('*.py'):
    table = symtable.symtable(path.read_text(encoding='utf-8'), str(path), 'exec')
    known = {s.get_name() for s in table.get_symbols() if s.is_assigned() or s.is_imported()} | set(dir(builtins)) | {'__file__', '__name__'}
    def check(scope):
        for symbol in scope.get_symbols():
            if symbol.is_referenced() and symbol.is_global() and symbol.get_name() not in known:
                print(path.name, scope.get_name(), symbol.get_name())
        for child in scope.get_children():
            check(child)
    check(table)
