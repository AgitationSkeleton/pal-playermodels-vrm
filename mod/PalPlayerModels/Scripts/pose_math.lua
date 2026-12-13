local M={}
function M.mul(a,b)
    return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
end
function M.inverse(q) local n=q[1]^2+q[2]^2+q[3]^2+q[4]^2;assert(n>1e-12,"Invalid pose quaternion");return {-q[1]/n,-q[2]/n,-q[3]/n,q[4]/n} end
function M.rotate(q,p)
    local x,y,z=p[1],p[2],p[3];local qx,qy,qz,qw=q[1],q[2],q[3],q[4]
    local tx,ty,tz=2*(qy*z-qz*y),2*(qz*x-qx*z),2*(qx*y-qy*x)
    return x+qw*tx+(qy*tz-qz*ty),y+qw*ty+(qz*tx-qx*tz),z+qw*tz+(qx*ty-qy*tx)
end
function M.transform(t)
    local q=t.Rotation;local p=t.Translation;local s=t.Scale3D
    return {q={q.X,q.Y,q.Z,q.W},p={p.X,p.Y,p.Z},s={s.X,s.Y,s.Z}}
end
function M.compose(a,b)
    local p={b.p[1]*a.s[1],b.p[2]*a.s[2],b.p[3]*a.s[3]};local x,y,z=M.rotate(a.q,p)
    return {q=M.mul(a.q,b.q),p={a.p[1]+x,a.p[2]+y,a.p[3]+z},s={a.s[1]*b.s[1],a.s[2]*b.s[2],a.s[3]*b.s[3]}}
end
function M.align(a,b)
    local al=math.sqrt(a[1]^2+a[2]^2+a[3]^2);local bl=math.sqrt(b[1]^2+b[2]^2+b[3]^2)
    if al<.1 or bl<.1 then return {0,0,0,1},1,{0,0,1} end
    local x,y,z=a[1]/al,a[2]/al,a[3]/al;local u,v,w=b[1]/bl,b[2]/bl,b[3]/bl
    local dot=math.max(-1,math.min(1,x*u+y*v+z*w));local q
    if dot<-.999999 then
        local ax,ay,az=0,-z,y;if math.abs(x)<.8 then ax,ay,az=0,z,-y else ax,ay,az=-z,0,x end
        local length=math.sqrt(ax*ax+ay*ay+az*az);q={ax/length,ay/length,az/length,0}
    else
        q={y*w-z*v,z*u-x*w,x*v-y*u,1+dot}
        local length=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2);for i=1,4 do q[i]=q[i]/length end
    end
    return q,math.max(.2,math.min(5,bl/al)),{x,y,z}
end
function M.prepare(model,binding)
    model.compiled=false
    if model.proportional then
        local corrected=model.bind_origins;local raw_origins={};local bind_palette={}
        for i,b in ipairs(binding)do raw_origins[i]=model.palette[i].origin;bind_palette[i]={q=b.align,p=b.source}end
        for _,section in ipairs(model.sections)do for _,vertex in ipairs(section.vertices)do
            local p,n={0,0,0},{0,0,0};vertex.dq_influences={}
            for j=1,4 do local w=vertex.weights[j]
                if w>0 then local i=vertex.bones[j]+1;local origin=raw_origins[i]
                    for k=1,3 do p[k]=p[k]+w*(origin[k]+vertex.offsets[j][k]);n[k]=n[k]+w*vertex.normals[j][k]end
                    vertex.dq_influences[#vertex.dq_influences+1]={i,w}
                end
            end
            local length=math.sqrt(n[1]^2+n[2]^2+n[3]^2);if length<1e-12 then n={0,0,1};length=1 end
            vertex.bind_position=p;vertex.bind_normal={n[1]/length,n[2]/length,n[3]/length}
        end end
        -- Repose the bind mesh using rigid dual-quaternion blends too: otherwise the
        -- initial A/T-pose correction can flatten joints before animation starts.
        model.bind_origins=raw_origins;M.skin_dual(model,bind_palette,1);model.bind_origins=corrected
        for _,section in ipairs(model.sections)do for i,vertex in ipairs(section.vertices)do
            local p,n=section.positions[i],section.normals[i];vertex.bind_position={p.X,p.Y,p.Z};vertex.bind_normal={n.X,n.Y,n.Z}
        end end
        return
    end
    for _,section in ipairs(model.sections) do
        for _,vertex in ipairs(section.vertices) do
            for j=1,4 do
                if vertex.weights[j]>0 then
                    local bone=binding[vertex.bones[j]+1]
                    if bone.align then
                        local v=vertex.offsets[j];local n=vertex.normals[j];local axis=bone.axis;local ratio=bone.ratio
                        local dot=v[1]*axis[1]+v[2]*axis[2]+v[3]*axis[3]
                        v={v[1]+axis[1]*dot*(ratio-1),v[2]+axis[2]*dot*(ratio-1),v[3]+axis[3]*dot*(ratio-1)}
                        vertex.offsets[j]={M.rotate(bone.align,v)}
                        dot=n[1]*axis[1]+n[2]*axis[2]+n[3]*axis[3]
                        n={n[1]+axis[1]*dot*(1/ratio-1),n[2]+axis[2]*dot*(1/ratio-1),n[3]+axis[3]*dot*(1/ratio-1)}
                        vertex.normals[j]={M.rotate(bone.align,n)}
                    end
                end
            end
        end
    end
end
function M.skin_dual(model,palette,scale)
    for i,pose in ipairs(palette)do
        local q=pose.q;local length=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2);q={q[1]/length,q[2]/length,q[3]/length,q[4]/length};pose.unit=q
        local x,y,z=M.rotate(q,model.bind_origins[i]);local p=pose.p
        local d=M.mul({p[1]-x,p[2]-y,p[3]-z,0},q);pose.dual={d[1]*.5,d[2]*.5,d[3]*.5,d[4]*.5}
    end
    for _,section in ipairs(model.sections)do for vi,vertex in ipairs(section.vertices)do
        local qx,qy,qz,qw,dx,dy,dz,dw=0,0,0,0,0,0,0,0
        local reference=palette[vertex.dq_influences[1][1]].unit
        for _,influence in ipairs(vertex.dq_influences)do
            local pose=palette[influence[1]];local r,d=pose.unit,pose.dual;local w=influence[2]
            if r[1]*reference[1]+r[2]*reference[2]+r[3]*reference[3]+r[4]*reference[4]<0 then w=-w end
            qx=qx+r[1]*w;qy=qy+r[2]*w;qz=qz+r[3]*w;qw=qw+r[4]*w
            dx=dx+d[1]*w;dy=dy+d[2]*w;dz=dz+d[3]*w;dw=dw+d[4]*w
        end
        local length=math.sqrt(qx*qx+qy*qy+qz*qz+qw*qw);assert(length>1e-10,'Degenerate blended rotation')
        qx=qx/length;qy=qy/length;qz=qz/length;qw=qw/length
        dx=dx/length;dy=dy/length;dz=dz/length;dw=dw/length
        -- Removing the real/dual dot product affects only the scalar component of
        -- d * conjugate(q), so its translation vector can be evaluated directly.
        local ox,oy,oz=vertex.bind_position[1],vertex.bind_position[2],vertex.bind_position[3]
        local tx,ty,tz=2*(qy*oz-qz*oy),2*(qz*ox-qx*oz),2*(qx*oy-qy*ox)
        local p=section.positions[vi]
        p.X=(ox+qw*tx+qy*tz-qz*ty+2*(-dw*qx+dx*qw-dy*qz+dz*qy))*scale
        p.Y=(oy+qw*ty+qz*tx-qx*tz+2*(-dw*qy+dx*qz+dy*qw-dz*qx))*scale
        p.Z=(oz+qw*tz+qx*ty-qy*tx+2*(-dw*qz-dx*qy+dy*qx+dz*qw))*scale
        ox,oy,oz=vertex.bind_normal[1],vertex.bind_normal[2],vertex.bind_normal[3]
        tx,ty,tz=2*(qy*oz-qz*oy),2*(qz*ox-qx*oz),2*(qx*oy-qy*ox)
        local n=section.normals[vi];n.X=ox+qw*tx+qy*tz-qz*ty;n.Y=oy+qw*ty+qz*tx-qx*tz;n.Z=oz+qw*tz+qx*ty-qy*tx

    end end
end
function M.skin(model,palette,scale)
    if model.proportional then return M.skin_dual(model,palette,scale)end
    -- Compile sparse, weighted influences once; use one rotation matrix per bone per frame.
    if not model.compiled then
        for _,section in ipairs(model.sections) do
            for _,vertex in ipairs(section.vertices) do
                vertex.influences={}
                for j=1,4 do
                    local w=vertex.weights[j]
                    if w>0 then
                        local v,n=vertex.offsets[j],vertex.normals[j]
                        vertex.influences[#vertex.influences+1]={vertex.bones[j]+1,w,v[1]*w,v[2]*w,v[3]*w,n[1]*w,n[2]*w,n[3]*w}
                    end
                end
            end
        end
        model.compiled=true
    end
    for _,pose in ipairs(palette) do
        local x,y,z,w=pose.q[1],pose.q[2],pose.q[3],pose.q[4]
        pose.m={1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),
                2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),
                2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)}
    end
    for _,section in ipairs(model.sections) do
        for vi,vertex in ipairs(section.vertices) do
            local x,y,z,nx,ny,nz=0,0,0,0,0,0
            for _,v in ipairs(vertex.influences) do
                local pose=palette[v[1]];local m,p=pose.m,pose.p;local w=v[2]
                local ox,oy,oz=v[3]*scale,v[4]*scale,v[5]*scale
                x=x+p[1]*w+m[1]*ox+m[2]*oy+m[3]*oz
                y=y+p[2]*w+m[4]*ox+m[5]*oy+m[6]*oz
                z=z+p[3]*w+m[7]*ox+m[8]*oy+m[9]*oz
                ox,oy,oz=v[6],v[7],v[8]
                nx=nx+m[1]*ox+m[2]*oy+m[3]*oz
                ny=ny+m[4]*ox+m[5]*oy+m[6]*oz
                nz=nz+m[7]*ox+m[8]*oy+m[9]*oz
            end
            local p=section.positions[vi];p.X=x;p.Y=y;p.Z=z
            local n=section.normals[vi];local length=math.sqrt(nx*nx+ny*ny+nz*nz)
            if length<1e-9 then nx,ny,nz,length=0,0,1,1 end
            n.X=nx/length;n.Y=ny/length;n.Z=nz/length
        end
    end
end

return M
