import os,re,sys
HERE=os.path.dirname(os.path.abspath(__file__))
src=open(os.path.join(HERE,'exercise-library.md')).read()
sec=None; rows=[]
for line in src.splitlines():
    m=re.match(r'^### (.+)',line)
    if m: sec=m.group(1).strip(); continue
    if sec and line.startswith('| ') and not line.startswith('| id') and not line.startswith('| ---'):
        c=[x.strip() for x in line.strip('|').split('|')]
        if len(c)<5: continue
        def mus(s): 
            s=re.sub(r'\([^)]*\)','',s)
            return [x.strip() for x in s.split(',') if x.strip()]
        rows.append((sec,c[0],c[1],c[2],mus(c[3]),mus(c[4])))
muscles=["chest_upper","chest_mid","chest_lower","delts_front","delts_side","delts_rear","rotator_cuff","biceps","brachialis","triceps_long","triceps_lateral_medial","forearm_flexors","forearm_extensors","lats","traps_upper","traps_mid_lower","rhomboids","teres_major","erectors","abs_rectus","obliques","transverse_abdominis","hip_flexors","glute_max","glute_med_min","adductors","abductors_tfl","quads","hamstrings","calves_gastrocnemius","calves_soleus","tibialis","neck"]
def camel(s):
    p=s.split('_'); return p[0]+''.join(x.capitalize() for x in p[1:])
for r in rows:
    for m in r[4]+r[5]:
        assert m in muscles,(r,m)
out=[]
out.append("// Generated from skills/exercise-library.md. Muscle tags are written from standard functional anatomy.\n// Primary muscles get 1.0 set credit, secondary 0.5.\n\nimport Foundation\n")
out.append("extension ExerciseCatalog {\n    static let all: [CatalogExercise] = [")
for sec,i,n,eq,p,s in rows:
    n=n.replace('"','\\"')
    pl=", ".join("."+camel(x) for x in p); sl=", ".join("."+camel(x) for x in s)
    out.append(f'        CatalogExercise(id: "{i}", name: "{n}", category: "{sec}", equipment: "{eq}", primary: [{pl}], secondary: [{sl}]),')
out.append("    ]\n}\n")
open(sys.argv[1],'w').write("\n".join(out))
print(len(rows))
