make_transform_matrix :: (position: Vector3, orientation: Quaternion, in_scale: Vector3) -> Matrix4 {
    mat := rotation_matrix(Matrix4, orientation);
    scale(*mat, in_scale);
    mat._14 = position.x;
    mat._24 = position.y;
    mat._34 = position.z;
    return mat;
}

decompose_transform_matrix :: (transform: *Matrix4, out_position: *Vector3, out_orientation: *Quaternion, out_scale: *Vector3) {
    out_position.* = Vector3.{transform._14, transform._24, transform._34};

    col0 := Vector3.{transform._11, transform._21, transform._31};
    col1 := Vector3.{transform._12, transform._22, transform._32};
    col2 := Vector3.{transform._13, transform._23, transform._33};

    out_scale.x = length(col0);
    out_scale.y = length(col1);
    out_scale.z = length(col2);

    right_axis := col0 / out_scale.x;
    fore_axis  := col1 / out_scale.y;
    up_axis    := col2 / out_scale.z;
    out_orientation.* = make_quat(right_axis, fore_axis, up_axis);
}

make_normal_matrix :: (m: Matrix4) -> Matrix4 {
  c0 := Vector3.{m._11, m._21, m._31};
  c1 := Vector3.{m._12, m._22, m._32};
  c2 := Vector3.{m._13, m._23, m._33};

  n0 := cross(c1, c2);
  n1 := cross(c2, c0);                                                                              
  n2 := cross(c0, c1);
  
  // keep normals facing out when the transform is mirrored                                         
  if dot(c0, n0) < 0 { n0 = -n0; n1 = -n1; n2 = -n2; }
                                                                                                    
  r := Matrix4_Identity;
  r._11 = n0.x;  r._12 = n1.x;  r._13 = n2.x;
  r._21 = n0.y;  r._22 = n1.y;  r._23 = n2.y;
  r._31 = n0.z;  r._32 = n1.z;  r._33 = n2.z;                                                       
  return r;
}   

// Copyright (c) 2026 Trace Myers
// Licensed under the MIT License. See LICENSE file in the project root for license information.
