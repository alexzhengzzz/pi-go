#pragma once
#include "RiverMesh.h"

namespace river {
// Solve the two segments about the bend plane, with a preferred direction
// for knees and elbows. The hands and soles are the constrained endpoints.
inline Vec joint(Vec root, Vec end, Vec bend, float upper, float lower) {
    Vec axis=unit(end-root);
    float d=std::max(.001f,dot(axis,end-root));
    float along=(upper*upper-lower*lower+d*d)/(2*d);
    float h=std::sqrt(std::max(0.f,upper*upper-along*along));
    return root+axis*along+unit(bend-axis*dot(axis,bend))*h;
}

struct Stroke {
    Vec hip, neck, right, front, high, low, shaft, tip;
    float reach, load, recovery;
    Stroke(float t, float phase, float effort, float turn) {
        reach = std::cos(phase)*effort-.32f*(1-effort);
        float swing=std::sin(phase)*effort;
        load=std::max(0.f,swing);
        recovery=std::max(0.f,-swing);
        float breath=.009f*std::sin(1.8f*t);
        hip={-.024f+.073f*reach+.035f*load,.985f-.102f*load-.02f*reach,.085f*reach};
        float twist=.72f-.42f*reach-.13f*swing+.09f*turn;
        right={std::cos(twist),0,-std::sin(twist)};
        front=cross(right,UP);
        Vec spine=unit({.18f+.14f*reach+.14f*load+.05f*turn,1,.27f+.31f*reach+.13f*load});
        neck=hip+spine*(.55f+breath);

        // A rigid paddle. Prescribe the depth of the blade, then solve both
        // grip heights along the same shaft. Feather outwards on the return.
        float x=.46f+.193f*recovery+.065f*(1-effort)-.046f*turn;
        float z=.54f*reach-.11f;
        shaft={x,-std::sqrt(1-x*x-z*z),z};
        low={.515f+.067f*reach+.065f*recovery,.028f-.275f*swing-1.48f*shaft.y+breath,
            .27f+.41f*reach+.052f*recovery};
        high=low-shaft*.49f;
        tip=low+shaft*1.48f;
    }
};

class Raft : public RiverMesh {
    static constexpr Vec CLOTH{66,74,79}, STRAW{134,98,62}, SKIN{149,89,56}, ROPE{146,110,72};
    float time, phase, power, turn;
    uint32_t seed;
    float random() {
        seed=seed*1664525u+1013904223u;
        return (seed>>8)*(1.f/16777216);
    }
    Vec shade(Vec color,Vec n,float ao=1) const {
        float sun=std::max(0.f,dot(n,Vec{-.21f,.54f,.815f}));
        float light=.47f+.26f*n.y+.12f*n.x+.82f*sun;
        float rim=std::max(0.f,.42f+n.z+.23f*n.y);
        return (color*light+Vec{117,69,21}*(rim*rim)+Vec{6,10,13})*ao;
    }
    // A narrow strip for reed fibres, seams, knots and cords.
    void fibre(Vec a,Vec b,float width,Vec color,float taper=1) {
        Vec side=unit(cross(b-a,Vec{0, .31f,-1}))*width;
        quad(vertex(a-side,color),vertex(a+side,color),vertex(b+side*taper,color),vertex(b-side*taper,color));
    }
    template<class Surface>
    void grid(int rings,int sides,Surface surface) {
        std::array<Vertex,97> prev;
        for(int i=0;i<=rings;i++){
            Vertex left{},above{};
            for(int j=0;j<=sides;j++){
                Vertex here=surface(float(i)/rings,TAU*j/sides);
                if(i && j) quad(above,prev[j],here,left);
                if(i) above=prev[j];
                prev[j]=here;
                left=here;
            }
        }
    }
    void tube(Vec a,Vec b,float ra,float rb,Vec color,int sides=10) {
        Vec axis=unit(b-a);
        Vec u=unit(cross(axis,std::abs(axis.z)>.9f?UP:FORWARD)),v=cross(axis,u);
        grid(1,sides,[&](float k,float theta){
            Vec n=u*std::cos(theta)+v*std::sin(theta);
            return vertex(mix(a,b,k)+n*(ra+(rb-ra)*k),shade(color,n));
        });
    }
    void oval(Vec center,Vec radius,Vec color,int sides=12) {
        grid(7,sides,[&](float k,float theta){
            Vec n={std::sin(k*TAU*.5f)*std::cos(theta),std::cos(k*TAU*.5f),std::sin(k*TAU*.5f)*std::sin(theta)};
            return vertex(center+Vec{n.x*radius.x,n.y*radius.y,n.z*radius.z},shade(color,n));
        });
    }
    float shadow(Vec p,Vec hip) const {
        float dx=p.x-hip.x-.11f,dz=p.z-hip.z+.56f;
        float ao=1-.62f/(1+dx*dx*13+dz*dz*2.4f);
        for(float side:{-1.f,1.f}){
            float x=p.x-side*.215f,z=p.z-side*.245f-.04f;
            ao*=1-.78f/(1+x*x*140+z*z*63);
        }
        return ao;
    }
    void bamboo(Vec hip) {
        // Tapered culms, staggered cut ends and irregular raised nodes.
        for(int i=-4;i<=4;i++){
            float x=i*.139f, stern=-1.09f+random()*.095f, bow=3.24f+random()*.14f;
            Vec wood=Vec{157,98,48}*(.75f+random()*.38f);
            float offset=random()*.41f;
            grid(86,28,[&](float k,float a){
                float z=stern+(bow-stern)*k;
                float node=std::pow(std::max(0.f,std::cos(z*14+offset*13)),14.f);
                float radius=.071f-.007f*k+node*.003f;
                Vec n={std::cos(a),std::sin(a),0};
                Vec p=Vec{x,.04f+.007f*std::sin(z*3+i),z}+n*radius;
                float grain=1+.069f*std::sin(a*41+z)+.11f*(random()-.5f);
                Vec c=shade(wood,n,(.61f+.4f*n.y)*grain*(1-.46f*node));
                float glint=std::pow(std::max(0.f,n.y-.21f*n.x),24.f);
                c=c+Vec{85,63,33}*(glint*(.2f+.8f*random()));
                if(camera(p).y<.005f) c=c*.25f;
                return vertex(p,c*shadow(p,hip));
            });
            Vec center={x,.04f+.007f*std::sin(stern*3+i),stern-.001f};
            grid(3,26,[&](float k,float a){
                Vec n={std::cos(a),std::sin(a),0};
                float r=k<.2f?0:(k<.5f?.051f:(k<.8f?.053f:.071f));
                Vec p=center+n*r;
                Vec col=k<.5f?Vec{22,16,13}:wood*(.61f+.25f*n.y+.18f*random());
                return vertex(p,col*shadow(p,hip));
            });
            for(float z=stern+.18f+offset;z<bow;z+=.45f){
                float r=.072f-.0016f*(z-stern);
                Vec p={x,.04f+.007f*std::sin(z*3+i),z};
                tube(p-FORWARD*.009f,p+FORWARD*.009f,r,r,wood*(shadow(p,hip)*.72f),16);
            }
        }
        for(float z:{-.72f,.81f,2.96f}){
            Vec mid={0,.135f,z};
            tube(mid-RIGHT*.645f,mid+RIGHT*.645f,.033f,.031f,Vec{128,76,32},16);
            for(int i=-4;i<=4;i++){
                Vec p=mid+RIGHT*(i*.139f);
                for(int j=-2;j<=2;j++){
                    Vec a=p+Vec{-.065f,.04f,j*.011f},b=p+Vec{.065f,.04f,j*.011f};
                    fibre(a,b,.006f,ROPE*(.61f+random()*.35f));
                    for(float s:{-1.f,1.f}){
                        Vec knot=p+Vec{j*.011f,.041f,s*.03f};
                        fibre(knot,p+Vec{s*.063f+j*.006f,-.069f,-s*.082f},.006f,ROPE*(.51f+random()*.53f));
                    }
                }
            }
        }
    }
    void leg(const Stroke &s,float side) {
        Vec foot={side*.215f,.117f,side*.245f};
        Vec ankle=foot+UP*.078f;
        Vec hip=s.hip+RIGHT*(side*.113f);
        Vec knee=joint(hip,ankle,{side*.41f+.3f,0,1},.44f,.44f);
        oval(foot+Vec{.026f,.023f,.04f},{.063f,.029f,.137f},{70,46,27});
        oval(foot+Vec{.026f,.046f,.05f},{.055f,.03f,.113f},SKIN*.74f);
        tube(ankle-UP*.047f,knee,.042f,.077f,ROPE*.85f);
        for(int i=0;i<10;i++){
            Vec p=mix(ankle,knee,i*.038f);
            float r=.046f+i*.0014f;
            tube(p,p+unit(knee-ankle)*.014f,r,r-.002f,ROPE*(.66f+.4f*random()));
        }
        sleeve(hip,knee,.115f,.098f,CLOTH*.81f);
        sleeve(knee,mix(knee,ankle,.69f),.104f,.066f,CLOTH*.79f);
        oval(knee,{.101f,.106f,.101f},CLOTH*.7f);
    }
    void sleeve(Vec a,Vec b,float ra,float rb,Vec color) {
        Vec axis=unit(b-a);
        Vec u=unit(cross(axis,std::abs(axis.z)>.94f?UP:FORWARD)),v=cross(axis,u);
        grid(16,24,[&](float k,float theta){
            Vec n=u*std::cos(theta)+v*std::sin(theta);
            float fold=std::sin(theta*5+2*k)+.8f*std::cos(k*32+theta*3);
            float r=(ra+(rb-ra)*k)*(1+fold*.075f+.14f*std::sin(k*TAU*.5f));
            return vertex(mix(a,b,k)+n*r,shade(color,n,.92f+.14f*fold+.08f*random()));
        });
    }
    void arm(const Stroke &s,float side) {
        Vec shoulder=s.neck-UP*.052f+s.right*(side*.179f);
        Vec hand=side>0?s.low:s.high;
        Vec elbow=joint(shoulder,hand,{side*.92f,-.91f,-.45f},.32f,.34f);
        Vec cuff=mix(elbow,hand,.74f);
        sleeve(shoulder,elbow,.092f,.077f,CLOTH);
        oval(elbow,{.081f,.081f,.081f},CLOTH);
        sleeve(elbow,cuff,.084f,.071f,CLOTH);
        tube(mix(elbow,cuff,.9f),cuff,.072f,.068f,ROPE*.64f);
        tube(cuff,hand,.047f,.035f,SKIN);
        oval(hand,{.048f,.05f,.044f},SKIN);
        for(int i=-2;i<=1;i++){
            Vec p=hand+s.shaft*(i*.019f)+Vec{.01f,0,-.03f};
            oval(p,{.032f,.012f,.015f},SKIN*(1.03f+.04f*i),8);
        }
    }
