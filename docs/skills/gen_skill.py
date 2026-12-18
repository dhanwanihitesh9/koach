import os,re,sys
HERE=os.path.dirname(os.path.abspath(__file__))
wp=open(os.path.join(HERE,'workout-planner.md')).read()
lib=open(os.path.join(HERE,'exercise-library.md')).read()
# keep sections 1-14 (drop inputs section 2 since code describes inputs; drop 15-17)
parts=re.split(r'(?m)^## ',wp)
keep=[]
for p in parts[1:]:
    n=int(p.split('.')[0]) if p[0].isdigit() else 0
    if n in range(1,15) and n!=2: keep.append('## '+p.strip())
safety=lib.split('## Joint safety rules for the planner',1)[1].strip()
text="\n\n".join(keep)+"\n\n## 15. Joint safety\n\n"+safety
assert '"""#' not in text
out='// Generated from docs/skills/workout-planner.md and exercise-library.md. Edit those files, then regenerate.\n\nenum PlannerSkill {\n    static let version = "0.1"\n    static let rules = #"""\n'+text+'\n"""#\n}\n'
open(sys.argv[1],'w').write(out)
print(len(text.split()))
