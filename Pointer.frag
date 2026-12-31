#version 440
// Build from the plugin directory using ./build-shaders.sh.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float motif;
    float radiusPx;
    float gain;
    float cornerPx;
    vec2 surface;
    vec2 headPos;
    vec2 tailPos;
    vec4 toneA;
} ub;
float bell(float d) { return exp2(-d*d); }
float glow(vec2 p,vec2 span) { vec2 v=p/span;return exp2(-dot(v,v)); }
void main() {
    vec2 size=max(ub.surface,vec2(1.));
    vec2 p=qt_TexCoord0*size;
    float cr=min(ub.cornerPx,.5*min(size.x,size.y));
    vec2 edge=abs(p-.5*size)-.5*size+cr;
    float inside=cr-length(max(edge,0.))-min(max(edge.x,edge.y),0.);
    float mask=smoothstep(.0,2.1,inside);
    vec2 d=p-ub.headPos;
    vec2 drift=ub.headPos-ub.tailPos;
    float h=size.y;
    float r=max(12.,ub.radiusPx);
    float m=ub.motif;
    float f=0.;
    float u=d.x/r, v=d.y/h, z=p.y/h;
    float lag=clamp(drift.x/r,-1.,1.);
    float k=ub.headPos.y/h;
    if(m<1.5) { // diffused halo
        f=.78*glow(vec2(u,v),vec2(.65,.67))+.22*glow(vec2(u,v),vec2(.28,.29));
    } else if(m<2.5) { // three soft pools merge into one tail as the pointer moves
        vec2 span=vec2(.47*r,.49*h);
        f=.57*glow(d,span)+.30*glow(d+.46*drift,span*1.1)+.19*glow(d+drift,span*1.25);
    } else if(m<3.5) { // silk
        float warp=.18*sin(3.*u+ub.headPos.x*.009);
        f=.77*bell(u*.87)*bell((v+warp)*2.65)+.21*bell(u)*bell((v-warp)*2.);
    } else if(m<4.5) { // grazing light near the closest edge
        f=bell(u)*((1.-k)*bell(z*5.)+k*bell((1.-z)*5.))*1.18;
    } else if(m<5.5) { // soft upright pool, leaning into movement
        f=.87*bell((u+(.14+.24*lag)*v)*3.65)*bell((z-.5)*1.12);
    } else if(m<6.5) { // subdued reflection across the clock
        f=.77*glow(d,vec2(r*.51,h*.56))+.42*glow(vec2(p.x+ub.headPos.x-size.x,d.y),vec2(r*.52,h*.56));
    } else if(m<7.5) { // dawn
        f=bell(u*.88)*bell((1.-z)*2.3)*.95;
    } else if(m<8.5) { // defocused ring
        float dist=length(vec2(1.55*u,1.66*v));
        f=bell(dist)*.42+bell((dist-.59-.15*abs(lag))*3.9)*.54;
    } else if(m<9.5) { // matte, wide plateau with feathered ends
        f=.84*bell(max(0.,abs(u)-.28)*2.8)*bell((v*.62+(z-.5)*.38)*1.9);
    } else if(m<10.5) { // narrow horizontal ribbon
        f=bell(u*.94)*(.71*bell(v*5.2)+.29*bell(v*2.35));
    } else if(m<11.5) { // two blurred petals
        f=.62*glow(vec2(u-.36,v+.18),vec2(.41,.37))+.62*glow(vec2(u+.36,v-.18),vec2(.41,.37));
    } else if(m<12.5) { // circular pearl
        float unit=min(.32*r,.55*h);
        f=.74*glow(d,vec2(unit))+.33*glow(d,vec2(unit*.43));
    } else if(m<13.5) { // canopy
        f=bell(u*.95)*bell(z*2.3)*.96;
    } else if(m<14.5) { // reflected spot, primary on the nearer lip
        f=bell(u*1.65)*(.51*bell(v*2.8)+.73*bell((z+k-1.)*3.)*bell((u+lag*.45)*2.));
    } else { // veil, folds gently when changing direction
        f=.78*glow(vec2(u+.25*lag,v+.14*lag),vec2(1.03,.73))+.16*bell(u*2.)*bell(v*3.);
    }
    float alpha=ub.qt_Opacity*mask*ub.gain*min(f,1.);
    fragColor=vec4(ub.toneA.rgb*alpha,alpha);
}
