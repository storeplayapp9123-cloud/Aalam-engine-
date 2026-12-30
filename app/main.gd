extends Node3D

var world := Node3D.new()
var cam := Camera3D.new()
var hud := Control.new()
var last_text = null
var player: CharacterBody3D
var player_anim: AnimationPlayer
var spawn := Vector3(0, 1, 3)
var yaw := 0.0
var pitch := 0.45
var dist := 9.0
var looks := {}
var joy_id := -1
var jump_id := -1
var joy := Vector2.ZERO
var jump := false
var sun: DirectionalLight3D
var movers := []
var clock := 0.0

func _ready():
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color("#2B2B33")
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color.WHITE
    env.ambient_light_energy = 0.4
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-50, -30, 0)
    light.shadow_enabled = true
    add_child(light)
    sun = light
    add_child(world)
    add_child(cam)
    var layer := CanvasLayer.new()
    add_child(layer)
    hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud.draw.connect(draw_hud)
    layer.add_child(hud)
    var timer := Timer.new()
    timer.wait_time = 0.5
    timer.autostart = true
    timer.timeout.connect(load_scene)
    add_child(timer)
    load_scene()

func screen() -> Vector2:
    return get_viewport().get_visible_rect().size

func joy_center() -> Vector2:
    return Vector2(170, screen().y - 170)

func jump_center() -> Vector2:
    return screen() - Vector2(150, 150)

func draw_hud():
    hud.draw_circle(joy_center(), 100, Color(1, 1, 1, 0.12))
    hud.draw_circle(joy_center() + joy * 70, 45, Color(1, 1, 1, 0.4))
    hud.draw_circle(jump_center(), 70, Color(0.83, 0.69, 0.22, 0.7 if jump else 0.4))

func _unhandled_input(event):
    if event is InputEventScreenTouch:
        if event.pressed:
            if event.position.distance_to(joy_center()) < 160:
                joy_id = event.index
                joy = ((event.position - joy_center()) / 100.0).limit_length(1.0)
            elif event.position.distance_to(jump_center()) < 100:
                jump_id = event.index
                jump = true
            else:
                looks[event.index] = event.position
        else:
            if event.index == joy_id:
                joy_id = -1
                joy = Vector2.ZERO
            if event.index == jump_id:
                jump_id = -1
                jump = false
            looks.erase(event.index)
    elif event is InputEventScreenDrag:
        if event.index == joy_id:
            joy = ((event.position - joy_center()) / 100.0).limit_length(1.0)
        elif looks.has(event.index):
            if looks.size() == 1:
                yaw -= event.relative.x * 0.006
                pitch = clampf(pitch + event.relative.y * 0.006, -0.2, 1.4)
            else:
                for id in looks:
                    if id != event.index:
                        var before: float = looks[event.index].distance_to(looks[id])
                        var after: float = event.position.distance_to(looks[id])
                        if after > 1.0:
                            dist = clampf(dist * before / after, 3.0, 40.0)
                        break
            looks[event.index] = event.position
    hud.queue_redraw()

func vec(a, fallback := Vector3.ONE) -> Vector3:
    if a is Array and a.size() == 3:
        return Vector3(a[0], a[1], a[2])
    return fallback

func load_scene():
    var text := FileAccess.get_file_as_string("user://scene.json")
    if text == last_text:
        return
    last_text = text
    var data = JSON.parse_string(text) if text != "" else {}
    if not data is Dictionary:
        return
    for child in world.get_children():
        child.queue_free()
    player = null
    player_anim = null
    movers.clear()
    apply_settings(data.get("settings", {}))
    if data.get("ground", true):
        add_object({"type": "plane", "position": [0, -0.5, 0], "size": [40, 1, 40], "color": "#4C7A4C"})
    for item in data.get("objects", []):
        add_object(item)
    var p = data.get("player", {})
    if p is Dictionary:
        add_player(p)

func add_object(item: Dictionary):
    var type: String = item.get("type", "cube")
    var pos := vec(item.get("position"), Vector3.ZERO)
    var size := vec(item.get("size"))
    if type == "model":
        var model := load_model(item.get("file", ""))
        if model:
            model.position = pos
            model.rotation_degrees = vec(item.get("rotation"), Vector3.ZERO)
            model.scale = size
            world.add_child(model)
            add_mover(item, model, model, Vector3.ONE)
            play(find_anim(model), [item.get("animation", "")])
        return
    var mesh: PrimitiveMesh
    var shape: Shape3D
    if type == "sphere":
        var ball := SphereMesh.new()
        ball.radius = size.x / 2.0
        ball.height = size.x
        mesh = ball
        shape = SphereShape3D.new()
        shape.radius = size.x / 2.0
    elif type == "plane":
        var flat := PlaneMesh.new()
        flat.size = Vector2(size.x, size.z)
        mesh = flat
        shape = BoxShape3D.new()
        shape.size = Vector3(size.x, 0.1, size.z)
    else:
        var box := BoxMesh.new()
        box.size = size
        mesh = box
        shape = BoxShape3D.new()
        shape.size = size
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(item.get("color", "#D4AF37"))
    var view := MeshInstance3D.new()
    view.mesh = mesh
    view.material_override = mat
    var col := CollisionShape3D.new()
    col.shape = shape
    if type == "plane":
        col.position.y = -0.05
    var body: PhysicsBody3D
    if item.get("physics", "static") == "dynamic":
        body = RigidBody3D.new()
        body.mass = max(float(item.get("mass", 1.0)), 0.01)
        body.linear_damp = float(item.get("drag", 0.0))
        body.angular_damp = float(item.get("angular_drag", 0.05))
    elif item.has("keys"):
        body = AnimatableBody3D.new()
    else:
        body = StaticBody3D.new()
    body.position = pos
    body.rotation_degrees = vec(item.get("rotation"), Vector3.ZERO)
    body.add_child(view)
    body.add_child(col)
    world.add_child(body)
    if not body is RigidBody3D:
        add_mover(item, body, view, size)

func apply_settings(s: Dictionary):
    Engine.max_fps = int(s.get("fps", "60"))
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if s.get("vsync", true) else DisplayServer.VSYNC_DISABLED)
    var high: bool = s.get("quality", "High") == "High"
    get_viewport().msaa_3d = Viewport.MSAA_2X if high else Viewport.MSAA_DISABLED
    sun.shadow_enabled = high

func add_mover(item: Dictionary, node: Node3D, visual: Node3D, base: Vector3):
    var keys: Dictionary = item.get("keys", {})
    if keys.is_empty():
        return
    var times := keys.keys()
    times.sort_custom(func(a, b): return float(a) < float(b))
    movers.append({"node": node, "visual": visual, "base": base, "keys": keys, "times": times})

func _process(delta):
    clock = fmod(clock + delta, 2.0)
    for m in movers:
        if not is_instance_valid(m.node):
            continue
        var a: String = m.times[0]
        var b: String = m.times[-1]
        for t in m.times:
            if float(t) <= clock:
                a = t
        for t in m.times:
            if float(t) >= clock:
                b = t
                break
        var span := float(b) - float(a)
        var w := clampf((clock - float(a)) / span, 0.0, 1.0) if span > 0.0 else 0.0
        var from: Dictionary = m.keys[a]
        var to: Dictionary = m.keys[b]
        m.node.position = vec(from.get("position")).lerp(vec(to.get("position")), w)
        m.node.rotation_degrees = vec(from.get("rotation")).lerp(vec(to.get("rotation")), w)
        m.visual.scale = vec(from.get("size")).lerp(vec(to.get("size")), w) / m.base

func load_model(file: String) -> Node3D:
    var path := "res://models/" + file
    if file == "" or not FileAccess.file_exists(path):
        return null
    var doc := GLTFDocument.new()
    var state := GLTFState.new()
    if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", state) != OK:
        return null
    return doc.generate_scene(state) as Node3D

func find_anim(node: Node) -> AnimationPlayer:
    var found := node.find_children("*", "AnimationPlayer", true, false)
    return found[0] if found.size() > 0 else null

func play(anim: AnimationPlayer, wanted: Array):
    if anim == null:
        return
    var names := anim.get_animation_list()
    if names.is_empty():
        return
    var pick: String = names[0]
    for w in wanted:
        var hits := Array(names).filter(func(n): return w != "" and n.to_lower().contains(w.to_lower()))
        if hits.size() > 0:
            pick = hits[0]
            break
    if anim.current_animation != pick:
        anim.get_animation(pick).loop_mode = Animation.LOOP_LINEAR
        anim.play(pick, 0.2)

func add_player(p: Dictionary):
    player = CharacterBody3D.new()
    spawn = vec(p.get("position"), Vector3(0, 1, 3))
    player.position = spawn
    var col := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.35
    capsule.height = 1.6
    col.shape = capsule
    player.add_child(col)
    var model := load_model(p.get("model", ""))
    if model:
        model.position.y = -0.8
        model.scale = vec(p.get("size"))
        player.add_child(model)
        player_anim = find_anim(model)
    else:
        var view := MeshInstance3D.new()
        var body := CapsuleMesh.new()
        body.radius = 0.35
        body.height = 1.6
        view.mesh = body
        player.add_child(view)
        var nose := MeshInstance3D.new()
        var tip := BoxMesh.new()
        tip.size = Vector3(0.2, 0.2, 0.3)
        nose.mesh = tip
        nose.position = Vector3(0, 0.4, 0.4)
        player.add_child(nose)
    world.add_child(player)

func _physics_process(delta):
    var target := Vector3.ZERO
    if is_instance_valid(player):
        var move := Vector3(joy.x, 0, joy.y).rotated(Vector3.UP, yaw)
        player.velocity.x = move.x * 5.0
        player.velocity.z = move.z * 5.0
        if not player.is_on_floor():
            player.velocity += player.get_gravity() * delta
        elif jump:
            player.velocity.y = 5.5
        player.move_and_slide()
        for i in player.get_slide_collision_count():
            var hit := player.get_slide_collision(i)
            if hit.get_collider() is RigidBody3D:
                hit.get_collider().apply_central_impulse(-hit.get_normal() * 0.4)
        if move.length() > 0.1:
            player.rotation.y = atan2(move.x, move.z)
        if player.position.y < -20:
            player.position = spawn
            player.velocity = Vector3.ZERO
        if not player.is_on_floor():
            play(player_anim, ["jump", "fall", "idle"])
        elif move.length() > 0.1:
            play(player_anim, ["run", "walk"])
        else:
            play(player_anim, ["idle"])
        target = player.position
    var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    cam.look_at_from_position(target + dir * dist, target)
