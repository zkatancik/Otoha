"""Replay each published BroadLink remote ID through native discovery, authentication and IR send."""
import ast
from collections import Counter
from pathlib import Path
import subprocess
import threading


def replay(binary, host, registry, fixture, signal):
    # The module also imports third-party hardware drivers. Read its literal
    # product table without importing the module or installing vendor packages.
    assignments = ast.parse(Path(registry).read_text()).body
    table = next(node.value for node in assignments if isinstance(node, ast.Assign)
                 and any(isinstance(t, ast.Name) and t.id == "SUPPORTED_TYPES" for t in node.targets))
    products = {kind.id: entries for kind, entries in zip(table.keys, table.values)}
    ordinary = {"rmmini", "rmpro"}
    extended = {"rmminib", "rm4mini", "rm4pro"}
    models = Counter()
    # Reuse one local server. The CLI exits only after the reply to its last packet.
    with fixture(0, "001122334455") as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            for kind in sorted(ordinary | extended):
                for product, (name, _) in ast.literal_eval(products[kind]).items():
                    server.product, server.extended = product, kind in extended
                    server.actions.clear()
                    server.sent.clear()
                    label = subprocess.check_output([str(binary), "--broadlink-product", host, str(server.server_address[1])],
                                                    text=True, timeout=10).strip()
                    assert label == "BroadLink " + name, (hex(product), label, name)
                    assert server.actions == [2] and server.sent == [signal], (hex(product), server.actions, server.sent)
                    models[name] += 1
            # A real non-IR product in the same registry must never receive a write.
            server.product = next(iter(ast.literal_eval(products["a1"])))
            server.actions.clear()
            label = subprocess.check_output([str(binary), "--broadlink-product", host, str(server.server_address[1])],
                                            text=True, timeout=10).strip()
            assert label == "unsupported" and not server.actions, label
        finally:
            server.shutdown()
    assert models, "BroadLink reference contains no remote models"
    print(f"Replayed {sum(models.values())} infrared product IDs across {len(models)} BroadLink catalog labels.")
    return dict(models)
