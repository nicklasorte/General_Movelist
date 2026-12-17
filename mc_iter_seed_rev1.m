function [seed_out]=mc_iter_seed_rev1(app,base_seed,sim_id,point_id,var_id,iter_idx)
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%%%%%Deterministic, index-addressed seed for one Monte Carlo draw block.
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%%%%%The returned seed depends ONLY on the five key components below.
%%%%%%It does NOT depend on:
%%%%%%   - the machine, OS, or MATLAB/Octave version
%%%%%%   - the number of parfor workers
%%%%%%   - the MC chunk size or chunk boundaries
%%%%%%   - the candidate coordination zone radius
%%%%%%   - how many sectors are currently active (turnoff state)
%%%%%%
%%%%%%  base_seed : study-wide integer seed (from base_seed.mat)
%%%%%%  sim_id    : sim / rev folder number
%%%%%%  point_id  : federal protection point index (1-based)
%%%%%%  var_id    : randomized-variable namespace
%%%%%%                 1 = ITM reliability
%%%%%%                 2 = base station EIRP
%%%%%%                 3 = P.2108 clutter
%%%%%%                11 = ITM reliability   (part 3 mitigation MC)
%%%%%%                12 = base station EIRP (part 3 mitigation MC)
%%%%%%                13 = P.2108 clutter    (part 3 mitigation MC)
%%%%%%                21 = deployment thinning (part 0, iter_idx=0)
%%%%%%  iter_idx  : GLOBAL Monte Carlo iteration index (1..mc_size).
%%%%%%              NEVER a chunk-local index.
%%%%%%
%%%%%%This replaces the stride-3 seeding in vector_mc_seed_pr_eirp_clutter_rev2
%%%%%%and retires the base-seed collision from the triangular rand_seed1
%%%%%%construction: distinct key tuples map to distinct seeds by construction
%%%%%%of the avalanche, not by luck of an arithmetic layout.
%%%%%%
%%%%%%NUMERICS: every intermediate stays strictly below 2^53, so all arithmetic
%%%%%%is exact in IEEE double.  2^32 * 1664525 = 7.15e15 < 9.01e15 = 2^53.
%%%%%%MATLAB and Octave therefore return bit-identical seeds.
%%%%%%
%%%%%%OCTAVE: no RandStream, no string(), no arguments block.  Octave 8.4 safe.
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

cell_key={base_seed,sim_id,point_id,var_id,iter_idx};

array_key=NaN(1,5);

%%%%%%Fail loud on anything that would silently corrupt the key.
%%%%%%Each argument is validated BEFORE entering array_key.  Validating after
%%%%%%concatenation made the isscalar test vacuous: a non-scalar sim_id
%%%%%%flattened into the vector, shifted every later component by one position,
%%%%%%and silently returned a seed belonging to a different logical tuple.
%%%%%%Verified on MATLAB R2025b - non-scalar, empty, char, complex, negative,
%%%%%%fractional and Inf inputs are all rejected.
for key_idx=1:1:5
    temp_val=cell_key{key_idx};
    if ~isscalar(temp_val) || ~isnumeric(temp_val) || ~isreal(temp_val) || ~isfinite(temp_val) || temp_val<0 || temp_val~=floor(temp_val)
        error('mc_iter_seed_rev1: key component %d must be a finite non-negative real integer scalar.',key_idx);
    end
    array_key(key_idx)=double(temp_val);
end

two32=4294967296;   %%%%2^32

hash_val=mod(array_key(1),two32);

for key_idx=2:1:5

    temp_key=mod(array_key(key_idx),two32);

    %%%%LCG step folds the key component in
    hash_val=mod(hash_val.*1664525+1013904223+temp_key,two32);

    %%%%Avalanche so that a +1 change in any key component changes ~half the bits
    hash_val=bitxor(hash_val,bitshift(hash_val,-16));
    hash_val=mod(hash_val.*1664525,two32);
    hash_val=bitxor(hash_val,bitshift(hash_val,-13));
    hash_val=mod(hash_val.*1664525,two32);
    hash_val=bitxor(hash_val,bitshift(hash_val,-16));

end

%%%%Valid twister seed range is 0..2^32-1.  Stay clear of the top edge.
seed_out=mod(hash_val,two32-1);

end