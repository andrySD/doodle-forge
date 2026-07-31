#!/usr/bin/env python3
"""Batch-render GLB models to isometric PNG sprites (Blender headless).

Run via Blender, not system Python:

  blender -b -P render_sprites.py -- \\
    --models-dir /path/to/glbs \\
    --out-dir ../../assets/sprites \\
    --manifest manifest.json

Args after ``--`` are for this script.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def _argv_after_double_dash() -> list[str]:
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1 :]
    return []


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--models-dir",
        required=True,
        type=Path,
        help="Directory containing .glb files",
    )
    parser.add_argument(
        "--out-dir",
        required=True,
        type=Path,
        help="Directory to write PNG sprites",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path(__file__).with_name("manifest.json"),
        help="JSON with size + models list",
    )
    parser.add_argument(
        "--size",
        type=int,
        default=None,
        help="Override manifest square resolution (e.g. 256)",
    )
    parser.add_argument(
        "--only",
        type=str,
        default=None,
        help="Comma-separated model basenames to render (subset)",
    )
    return parser.parse_args(_argv_after_double_dash())


def clear_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.armatures):
        for data in list(block):
            if data.users == 0:
                block.remove(data)


def mesh_objects() -> list[bpy.types.Object]:
    return [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]


def root_objects() -> list[bpy.types.Object]:
    return [obj for obj in bpy.context.scene.objects if obj.parent is None]


def combined_bounds(objects: list[bpy.types.Object]) -> tuple[Vector, Vector]:
    mins = Vector((math.inf, math.inf, math.inf))
    maxs = Vector((-math.inf, -math.inf, -math.inf))
    for obj in objects:
        for corner in obj.bound_box:
            world = obj.matrix_world @ Vector(corner)
            mins.x = min(mins.x, world.x)
            mins.y = min(mins.y, world.y)
            mins.z = min(mins.z, world.z)
            maxs.x = max(maxs.x, world.x)
            maxs.y = max(maxs.y, world.y)
            maxs.z = max(maxs.z, world.z)
    return mins, maxs


def center_model(meshes: list[bpy.types.Object]) -> None:
    """Translate root objects so the mesh AABB center sits at the origin."""
    mins, maxs = combined_bounds(meshes)
    center = (mins + maxs) * 0.5
    for obj in root_objects():
        obj.location -= center
    bpy.context.view_layer.update()


def setup_world_and_render(size: int) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = size
    scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.film_transparent = True
    scene.render.filepath = "//tmp_sprite"
    scene.display_settings.display_device = "sRGB"
    scene.view_settings.view_transform = "Standard"

    if hasattr(scene, "eevee"):
        eevee = scene.eevee
        if hasattr(eevee, "taa_render_samples"):
            eevee.taa_render_samples = 64

    # Transparent film: world should not contribute an opaque backdrop
    world = bpy.data.worlds.new("SpriteWorld")
    scene.world = world
    world.use_nodes = True
    nodes = world.node_tree.nodes
    links = world.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputWorld")
    bg = nodes.new("ShaderNodeBackground")
    bg.inputs[0].default_value = (0, 0, 0, 1)
    bg.inputs[1].default_value = 0.0
    links.new(bg.outputs[0], out.inputs[0])


def setup_camera(meshes: list[bpy.types.Object]) -> None:
    """Orthographic isometric camera framed tightly around mesh bounds."""
    bpy.ops.object.camera_add()
    cam = bpy.context.active_object
    cam.name = "SpriteCamera"

    # Isometric direction (camera sits on this ray looking at origin)
    direction = Vector((1.0, -1.0, 1.0)).normalized()
    cam.location = direction * 10.0
    cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "ORTHO"
    cam.data.clip_start = 0.01
    cam.data.clip_end = 1000.0

    bpy.context.view_layer.update()
    inv = cam.matrix_world.inverted()

    max_x = 0.0
    max_y = 0.0
    for obj in meshes:
        for corner in obj.bound_box:
            local = inv @ (obj.matrix_world @ Vector(corner))
            max_x = max(max_x, abs(local.x))
            max_y = max(max_y, abs(local.y))

    # Blender ortho_scale = full width of the orthographic view (larger axis)
    margin = 1.12
    cam.data.ortho_scale = max(max_x, max_y, 0.001) * 2.0 * margin
    bpy.context.scene.camera = cam


def setup_lights() -> None:
    bpy.ops.object.light_add(type="SUN", location=(3, -2, 5))
    key = bpy.context.active_object
    key.name = "KeySun"
    key.data.energy = 2.5
    key.rotation_euler = (math.radians(45), math.radians(15), math.radians(30))

    bpy.ops.object.light_add(type="SUN", location=(-2, 3, 2))
    fill = bpy.context.active_object
    fill.name = "FillSun"
    fill.data.energy = 1.0
    fill.rotation_euler = (math.radians(60), math.radians(-20), math.radians(-40))


def import_glb(path: Path) -> None:
    bpy.ops.import_scene.gltf(filepath=str(path))


def render_to(path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def render_one(models_dir: Path, out_dir: Path, name: str, size: int) -> None:
    glb = models_dir / f"{name}.glb"
    if not glb.is_file():
        raise FileNotFoundError(f"Missing GLB: {glb}")

    clear_scene()
    setup_world_and_render(size)
    import_glb(glb)

    meshes = mesh_objects()
    if not meshes:
        raise RuntimeError(f"No mesh objects after importing {glb}")

    center_model(meshes)
    setup_camera(meshes)
    setup_lights()

    out_path = out_dir / f"{name}.png"
    render_to(out_path)
    print(f"OK  {name} -> {out_path}")


def main() -> None:
    args = parse_args()
    models_dir = args.models_dir.expanduser().resolve()
    out_dir = args.out_dir.expanduser().resolve()
    manifest_path = args.manifest.expanduser().resolve()

    if not models_dir.is_dir():
        raise SystemExit(f"--models-dir not a directory: {models_dir}")
    if not manifest_path.is_file():
        raise SystemExit(f"--manifest not found: {manifest_path}")

    with manifest_path.open() as f:
        manifest = json.load(f)

    size = args.size or int(manifest.get("size", 256))
    models: list[str] = list(manifest["models"])
    if args.only:
        wanted = {n.strip() for n in args.only.split(",") if n.strip()}
        models = [m for m in models if m in wanted]
        missing = wanted - set(models)
        if missing:
            raise SystemExit(f"--only names not in manifest: {sorted(missing)}")

    print(f"models_dir={models_dir}")
    print(f"out_dir={out_dir}")
    print(f"size={size} count={len(models)}")

    failures: list[str] = []
    for name in models:
        try:
            render_one(models_dir, out_dir, name, size)
        except Exception as exc:  # noqa: BLE001 — batch must continue
            failures.append(f"{name}: {exc}")
            print(f"FAIL {name}: {exc}")

    if failures:
        print(f"\n{len(failures)} failure(s):")
        for line in failures:
            print(f"  - {line}")
        raise SystemExit(1)

    print(f"\nDone. Wrote {len(models)} sprites to {out_dir}")


if __name__ == "__main__":
    main()
