#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <vector>

namespace river {
// Local frame in metres, X starboard, Y up, Z towards the bow.
struct Vec {
    float x, y, z;
    Vec operator+(Vec b) const { return {x+b.x,y+b.y,z+b.z}; }
    Vec operator-(Vec b) const { return {x-b.x,y-b.y,z-b.z}; }
    Vec operator*(float s) const { return {x*s,y*s,z*s}; }
};
inline float dot(Vec a, Vec b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x}; }
inline Vec unit(Vec a) { return a*(1/std::sqrt(std::max(dot(a,a),1e-10f))); }
inline Vec mix(Vec a, Vec b, float k) { return a+(b-a)*k; }
constexpr Vec UP{0,1,0}, RIGHT{1,0,0}, FORWARD{0,0,1};
constexpr float TAU = 6.283185307f;

struct Vertex {
    Vec screen, rgb;
    Vertex operator+(Vertex b) const { return {screen+b.screen,rgb+b.rgb}; }
    Vertex operator-(Vertex b) const { return {screen-b.screen,rgb-b.rgb}; }
    Vertex operator*(float s) const { return {screen*s,rgb*s}; }
};

// Render only the small foreground, with a depth buffer for the overlapping
// reeds, limbs and oar. Resolve 2x2 samples into a premultiplied PixelMap.
class RiverMesh {
public:
    static constexpr int WIDTH = 720, HEIGHT = 560, LEFT = 180, TOP = 196;
    static constexpr int BYTES = WIDTH*HEIGHT*4;
    Vec right, up, ahead;
    float sink = 0;

    Vec camera(Vec p) const { return right*p.x+up*p.y+ahead*p.z-UP*sink; }
    static Vec project(Vec p) {
        float s = 512/(6+p.z);
        return {p.x*s,(2.94f-p.y)*s-251,p.z};
    }
    void begin(float yaw, float roll, float heave) {
        ahead = {std::sin(yaw),0,std::cos(yaw)};
        right = cross(UP,ahead)*std::cos(roll)+UP*std::sin(roll);
        up = cross(ahead,right);
        sink = heave;
        std::fill(samples.begin(),samples.end(),Sample{10,0});
    }
    Vertex vertex(Vec p, Vec rgb) const {
        Vec s = project(camera(p));
        return {{(s.x+LEFT)*4,(s.y+TOP)*4,s.z},rgb};
    }
    void triangle(Vertex a, Vertex b, Vertex c) {
        if (a.screen.y>b.screen.y) std::swap(a,b);
        if (b.screen.y>c.screen.y) std::swap(b,c);
        if (a.screen.y>b.screen.y) std::swap(a,b);
        const int y0 = row(a), y1 = row(b), y2 = row(c);
        if (y0==y2) return;
        const Vertex slope = (c-a)*(1/(c.screen.y-a.screen.y));
        Vertex edge = a+slope*(y0+.5f-a.screen.y);
        if (y0<y1) span(a,b,edge,slope,y0,y1);
        if (y1<y2) span(b,c,edge,slope,y1,y2);
    }
    void quad(Vertex a, Vertex b, Vertex c, Vertex d) {
        triangle(a,b,c);
        triangle(c,d,a);
    }
    void resolve(uint8_t *out) const {
        for (int y=0;y<HEIGHT;++y) {
            const Sample *s = &samples[y*2*STRIDE];
            for (int x=0;x<WIDTH;++x,s+=2) {
                auto a=s->color, b=s[1].color, c=s[STRIDE].color, d=s[STRIDE+1].color;
                for (int k=0;k<32;k+=8)
                    *out++ = (((a>>k)&255)+((b>>k)&255)+((c>>k)&255)+((d>>k)&255)+2)/4;
            }
        }
    }
private:
    struct Sample { float depth; uint32_t color; };
    static constexpr int STRIDE = WIDTH*2;
    std::vector<Sample> samples = std::vector<Sample>(STRIDE*HEIGHT*2);
    static int row(Vertex a) { return std::clamp(int(a.screen.y+.5f),0,HEIGHT*2); }
    static uint32_t channel(float x) { return uint32_t(std::clamp(x,0.f,255.f)); }
    void span(Vertex a, Vertex b, Vertex &edge, Vertex slope, int start, int end) {
        const Vertex step = (b-a)*(1/(b.screen.y-a.screen.y));
        Vertex shortEdge = a+step*(start+.5f-a.screen.y);
        for(int y=start;y<end;y++,edge=edge+slope,shortEdge=shortEdge+step) {
            Vertex l=edge, r=shortEdge;
            if(l.screen.x>r.screen.x) std::swap(l,r);
            int x=std::max(0,int(l.screen.x+.5f)), last=std::min(STRIDE,int(r.screen.x+.5f));
            if (last<=x) continue;
            const Vertex delta=(r-l)*(1/(r.screen.x-l.screen.x));
            Vertex p=l+delta*(x+.5f-l.screen.x);
            Sample *s=&samples[y*STRIDE+x];
            for(;x<last;x++,s++,p=p+delta) {
                if (p.screen.z>=s->depth) continue;
                s->depth=p.screen.z;
                s->color=0xff000000u | channel(p.rgb.x) | (channel(p.rgb.y)<<8) | (channel(p.rgb.z)<<16);
            }
        }
    }
};
}
