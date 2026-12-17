class_name River
extends MeshInstance3D
## A ribbon of water following the terrain's river centre line.

const HALF_WIDTH := 5.0
const STEP := 2.0


func _ready() -> void:
	var half := (Terrain.SIZE - 1) * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := int(half * 2 / STEP) + 1
	for i in n:
		var x := -half + i * STEP
		var zc := Terrain.river_z(x)
		st.add_vertex(Vector3(x, Terrain.WATER_Y, zc - HALF_WIDTH))
		st.add_vertex(Vector3(x, Terrain.WATER_Y, zc + HALF_WIDTH))
	for i in n - 1:
		var a := i * 2
		st.add_index(a)
		st.add_index(a + 2)
		st.add_index(a + 1)
		st.add_index(a + 1)
		st.add_index(a + 2)
		st.add_index(a + 3)
	st.generate_normals()
	mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
