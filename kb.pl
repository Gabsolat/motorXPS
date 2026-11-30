% Prolog expert system: industrial induction-motor fault diagnosis.
% All knowledge, calculation, deduction, abduction, consistency checking,
% explanation and maintenance planning live in this file.
:- use_module(library(http/json)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- dynamic obs/3, label/2.

% ---- Thresholds: th(Name, Value, Kind, Provenance) ----
% Kind: standard = taken from a standard; assumption = project assumption.
th(vib_high,4.5,standard,'ISO 20816-3 (ex ISO 10816-3) Group 2 rigid support, zone C/D boundary, mm/s rms').
th(volt_dev,10,standard,'NEMA MG 1 Part 12: rated operation within +/-10 percent voltage').
th(volt_unb,2,assumption,'Alert level; NEMA MG 1 Part 14 derating starts at 1 percent, 5 percent maximum').
th(rise_high,80,standard,'NEMA MG 1 Class B temperature rise (K) at 40 C ambient; insulation class assumed').
th(bearing_high,90,assumption,'Alarm level for grease-lubricated rolling bearing, deg C').
th(bearing_delta,12,assumption,'Bearing minus winding temperature, K').
th(cur_high,1.10,assumption,'Current ratio to rated; NEMA service factor 1.15 as ceiling').
th(load_high,1.0,standard,'Rated load ratio').
th(speed_dev,3,assumption,'Percent deviation from rated speed; typical slip 1 to 5 percent').
th(cur_unb,10,assumption,'Percent; current unbalance is several times voltage unbalance').
th(ambient_default,40,standard,'NEMA MG 1 reference ambient, deg C, used when ambient is missing (default rule)').
thv(N,V) :- th(N,V,_,_).

% ---- Engineering calculations (derived quantities) ----
derived(C,voltage_dev_pct,X) :- obs(C,voltage,V),obs(C,nominal_voltage,N),X is 100*abs(V-N)/N.
derived(C,speed_dev_pct,X)   :- obs(C,speed,W),obs(C,rated_speed,R),X is 100*abs(W-R)/R.
derived(C,temp_rise_K,X)     :- obs(C,temperature,T),( obs(C,ambient,A) -> true ; thv(ambient_default,A) ),X is T-A.
derived(C,bearing_delta_K,X) :- obs(C,bearing_temp,B),obs(C,temperature,T),X is B-T.
derived(C,current_ratio,X)   :- obs(C,current,I),obs(C,rated_current,R),X is I/R.
derived(C,vib_severity,X)    :- obs(C,vib,V),thv(vib_high,L),X is V/L.

% ---- Symbolic interpretation of measurements ----
symptoms([high_temp,high_bearing_temp,bearing_delta,high_vib,high_current,high_load,speed_dev,elec_abn]).
sym(C,elec_abn) :- ( derived(C,voltage_dev_pct,X),thv(volt_dev,L),X>L
                   ; obs(C,v_unb,U),thv(volt_unb,L2),U>L2
                   ; obs(C,i_unb,U2),thv(cur_unb,L3),U2>L3 ),!.
sym(C,high_temp)         :- derived(C,temp_rise_K,X),thv(rise_high,L),X>L.
sym(C,high_bearing_temp) :- obs(C,bearing_temp,B),thv(bearing_high,L),B>L.
sym(C,bearing_delta)     :- derived(C,bearing_delta_K,X),thv(bearing_delta,L),X>L.
sym(C,high_vib)          :- obs(C,vib,V),thv(vib_high,L),V>L.
sym(C,high_current)      :- derived(C,current_ratio,X),thv(cur_high,L),X>L.
sym(C,high_load)         :- ( obs(C,load_ratio,X) -> true ; derived(C,current_ratio,X) ),thv(load_high,L),X>L.
sym(C,speed_dev)         :- derived(C,speed_dev_pct,X),thv(speed_dev,L),X>L.

holds(C,not(S)) :- !, \+ holds(C,S).
holds(C,isolated_vib) :- !, sym(C,high_vib), \+ sym(C,high_temp), \+ sym(C,high_bearing_temp),
    \+ sym(C,bearing_delta), \+ sym(C,elec_abn), \+ sym(C,high_current), \+ sym(C,speed_dev).
holds(C,any_abn) :- !, symptoms(L), member(S,L), sym(C,S), !.
holds(C,S) :- sym(C,S).

% ---- Deductive diagnostic rules: rule(Id, Fault, Conditions). Defaults/exceptions via not/1 ----
rule(r1,bearing_fault,[high_bearing_temp,high_vib]).
rule(r2,rotor_imbalance,[high_vib,speed_dev]).
rule(r3,shaft_misalignment,[high_vib,bearing_delta,not(high_bearing_temp)]).
rule(r4,mechanical_looseness,[isolated_vib]).
rule(r5,overload,[high_current,high_load,not(elec_abn)]).        % exception: supply abnormality
rule(r6,thermal_fault,[high_temp,high_load]).
rule(r7,electrical_fault,[elec_abn]).
rule(r8,sensor_fault,[high_temp,not(high_load),not(high_current),not(high_bearing_temp)]). % uncorroborated reading
rule(r9,normal,[not(any_abn)]).                                   % default: healthy unless contradicted

% ---- Abductive explanation weights: expl(Fault, Symptom, Weight) (heuristic evidence, not probability) ----
expl(bearing_fault,high_bearing_temp,3). expl(bearing_fault,high_vib,2). expl(bearing_fault,bearing_delta,1).
expl(rotor_imbalance,high_vib,3).        expl(rotor_imbalance,speed_dev,1).
expl(shaft_misalignment,high_vib,2).     expl(shaft_misalignment,bearing_delta,2).
expl(mechanical_looseness,high_vib,3).
expl(overload,high_current,3). expl(overload,high_load,2). expl(overload,high_temp,1).
expl(thermal_fault,high_temp,3). expl(thermal_fault,high_load,1).
expl(electrical_fault,elec_abn,3). expl(electrical_fault,high_current,1). expl(electrical_fault,speed_dev,1).
expl(sensor_fault,high_temp,1).
% Consistency model: a fault is inconsistent with an observed symptom it excludes.
excl(sensor_fault,high_load). excl(sensor_fault,high_current). excl(sensor_fault,high_bearing_temp).
excl(overload,elec_abn). excl(shaft_misalignment,high_bearing_temp).

faults(Fs) :- setof(F,S^W^expl(F,S,W),Fs).
score(Syms,F,Sc) :- findall(W,(expl(F,S,W),memberchk(S,Syms)),Ws),sum_list(Ws,Sc).

% ---- Abductive diagnosis: minimal fault sets H with KB + H |= O ----
hyp([F]) :- faults(Fs),member(F,Fs).
hyp([A,B]) :- faults(Fs),member(A,Fs),member(B,Fs),A@<B.
covers(H,Syms) :- forall(member(S,Syms),(member(F,H),expl(F,S,_))).
abduce(Syms,Min) :- Syms\==[],findall(H,(hyp(H),covers(H,Syms)),All),
    include(minimal(All),All,Min0),predsort(bylen,Min0,Min).
minimal(All,H) :- \+ (member(H2,All),H2\==H,subset(H2,H)).
bylen(O,A,B) :- length(A,LA),length(B,LB),compare(O,LA-A,LB-B).

% ---- Consistency-based diagnosis ----
conflicts(Syms,H,Cs) :- findall(F-S,(member(F,H),member(S,Syms),excl(F,S)),Cs).
consistent_diagnoses(Syms,Abd,Cons) :- include([H]>>(conflicts(Syms,H,[])),Abd,Cons).

% ---- Maintenance actions and situation-calculus-style planning ----
repair(bearing_fault,replace_bearing). repair(rotor_imbalance,balance_rotor).
repair(shaft_misalignment,realign_shaft). repair(mechanical_looseness,tighten_mounting).
repair(overload,reduce_load). repair(thermal_fault,clean_cooling_path).
repair(electrical_fault,correct_supply). repair(sensor_fault,recalibrate_sensor).
act(stop_motor,[],[stopped],[running]).
act(test_motor,[repaired],[tested],[]).
act(restart_motor,[tested],[running],[stopped]).
act(A,[stopped],[inspected],[]) :- sub_atom(A,0,_,_,inspect_).
act(A,[stopped,inspected],[repaired],[]) :- repair(_,A),!.
plan(normal,[continue_monitoring]) :- !.
plan(F,[stop_motor,I,R,test_motor,restart_motor]) :- repair(F,R),atom_concat(inspect_,F,I).
step(A,S0,S) :- act(A,Pre,Add,Del),!,subset(Pre,S0),subtract(S0,Del,S1),union(S1,Add,S).
valid_plan([continue_monitoring]) :- !.
valid_plan(P) :- foldl(step,P,[running],S),memberchk(tested,S),memberchk(running,S).

% ---- Diagnosis, ranking, explanation ----
diagnose(C,F) :- diag(C,_,_,_,F).
diag(C,Syms,Fired,Rank,Top) :-
    symptoms(All),findall(S,(member(S,All),sym(C,S)),Syms),
    findall(R-F,(rule(R,F,Cs),forall(member(X,Cs),holds(C,X))),Fired),
    faults(Fs),findall(Sc-F,(member(F,Fs),score(Syms,F,Sc),Sc>0),L0),
    msort(L0,L1),reverse(L1,Rank),
    (   Syms==[] -> Top=normal
    ;   findall(Sc-F,(member(_-F,Fired),F\==normal,score(Syms,F,Sc)),L),L\==[]
        -> msort(L,SL),last(SL,_-Top)
    ;   Top=undetermined ).

why_not(C,F,Reason) :- rule(_,F,Cs),!,
    findall(X,(member(X,Cs),\+ holds(C,X)),M0),maplist(term_to_atom,M0,M),
    ( M==[] -> Reason='rule satisfied but outranked by stronger evidence' ; format(atom(Reason),'unmet conditions: ~w',[M]) ).

analyse(C,Out) :-
    statistics(cputime,T0),
    diag(C,Syms,Fired,Rank,Top),
    findall(K-V,derived(C,K,V),D0),dict_pairs(Der,d,D0),
    findall(K-V,obs(C,K,V),O0),dict_pairs(Obs,o,O0),
    findall(R,member(R-_,Fired),Rules),
    findall(F,member(_-F,Fired),Multi),
    sumlist_scores(Rank,Tot),
    findall(_{fault:F,score:Sc,conf:Cf},(member(Sc-F,Rank),Cf is Sc/Tot),Rk),
    findall(_{fault:F,reason:Re},(member(_-F,Rank),F\==Top,why_not(C,F,Re)),Rej),
    ( abduce(Syms,Abd0) -> true ; Abd0=[] ),
    findall(H,(member(H,Abd0),length(H,N),N=<2),Abd1),
    consistent_diagnoses(Syms,Abd1,Cons),
    findall(_{set:H,conflicts:Cf},(member(H,Abd1),conflicts(Syms,H,Cs),Cs\==[],maplist(term_to_atom,Cs,Cf)),Confl),
    ( Cons=[M1|_] -> length(M1,ML),include([H]>>length(H,ML),Cons,MinDiag) ; MinDiag=[] ),
    ( plan(Top,Plan0) -> true ; Plan0=[no_plan_undetermined_diagnosis] ),
    ( valid_plan(Plan0) -> Valid=true ; Valid=false ),
    ( memberchk(_{fault:Top,score:_,conf:TC},Rk) -> true ; TC=1.0 ),
    findall(K,(member(K,[voltage,nominal_voltage,current,rated_current,temperature,bearing_temp,vib,speed,rated_speed,load_ratio,v_unb,i_unb]),\+ obs(C,K,_)),Miss),
    format(atom(Text),'Diagnosis ~w. Symptoms ~w satisfied rules ~w. Alternatives rejected or outranked are listed with reasons.',[Top,Syms,Rules]),
    statistics(cputime,T1),Ms is (T1-T0)*1000,label(C,Truth),
    Out = _{id:C,truth:Truth,diagnosis:Top,confidence:TC,multiple:Multi,symptoms:Syms,rules:Rules,
            observed:Obs,derived:Der,ranking:Rk,rejected:Rej,abductive:Abd1,consistent:MinDiag,
            conflicts:Confl,missing:Miss,rationale:Text,plan:Plan0,plan_valid:Valid,ms:Ms}.
sumlist_scores([],1) :- !.
sumlist_scores(Rank,T) :- findall(S,member(S-_,Rank),Ss),sum_list(Ss,T).

% ---- JSON interface ----
load_case(D,Id) :-
    ( get_dict(id,D,I0) -> true ; I0=case ),format(atom(Id),'~w',[I0]),
    forall((get_dict(K,D,V),number(V)),assertz(obs(Id,K,V))),
    ( get_dict(true_fault,D,T),T\==null -> format(atom(TF),'~w',[T]) ; TF=none ),
    assertz(label(Id,TF)).
run :- json_read_dict(user_input,In),maplist(load_case,In.cases,Ids),
       maplist(analyse,Ids,Out),json_write_dict(current_output,_{results:Out},[width(0)]).
dump :- findall(_{name:N,value:V,kind:K,source:S},th(N,V,K,S),Ts),
        findall(_{id:R,fault:F,conditions:Cs},(rule(R,F,Cs0),maplist(term_to_atom,Cs0,Cs)),Rs),
        findall(_{fault:F,repair:A},repair(F,A),As),
        json_write_dict(current_output,_{thresholds:Ts,rules:Rs,actions:As},[width(0)]).
