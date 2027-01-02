"use client";

import React, { useState, useEffect, useCallback, useMemo } from 'react';
import { useAuthStore } from '@/store/authStore';
import api from '@/lib/api';
import notify from '@/lib/notify';
import {
  Check,
  ChevronDown,
  Globe,
  RotateCcw,
  AlertCircle,
  Loader2,
} from 'lucide-react';
import { cn } from '@/lib/utils';
import { useQueryClient } from '@tanstack/react-query';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import {
  MultiSelectSearchDropdown,
  DropdownItem
} from '@/components/shared/MultiSelectSearchDropdown';

interface LanguageItem {
  code: string;
  name: string;
  nativeName: string;
}

interface CountryItem {
  code: string;
  name: string;
}

interface ArtistItem {
  id: string;
  name: string;
  image: string;
  source?: string;
}

export function PreferencesSection() {
  const { user, updateUser } = useAuthStore();
  const queryClient = useQueryClient();

  const [isLoading, setIsLoading] = useState(true);
  const [isSaving, setIsSaving] = useState(false);
  const [saveSuccess, setSaveSuccess] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  // Metadata
  const [languagesList, setLanguagesList] = useState<LanguageItem[]>([]);
  const [countriesList, setCountriesList] = useState<CountryItem[]>([]);
  const [genresList, setGenresList] = useState<string[]>([]);

  // User Preferences Form State
  const [selectedLanguages, setSelectedLanguages] = useState<string[]>([]);
  const [selectedCountry, setSelectedCountry] = useState<string>('India');
  const [selectedGenres, setSelectedGenres] = useState<string[]>([]);
  const [selectedArtists, setSelectedArtists] = useState<ArtistItem[]>([]);
  const [age, setAge] = useState<string>('21');

  // Country Search & Dropdown
  const [countrySearch, setCountrySearch] = useState('');
  const [isCountryDropdownOpen, setIsCountryDropdownOpen] = useState(false);

  // Reset Personalization Modal
  const [isResetDialogOpen, setIsResetDialogOpen] = useState(false);
  const [isResetting, setIsResetting] = useState(false);
  const [resetSuccess, setResetSuccess] = useState(false);
  const [personalizationEnabled, setPersonalizationEnabled] = useState(true);
  const [isClearingHistory, setIsClearingHistory] = useState(false);

  // Load Metadata & Current Preferences
  useEffect(() => {
    let isMounted = true;
    async function loadData() {
      setIsLoading(true);
      try {
        const [metaRes, prefRes] = await Promise.all([
          api.get('/preferences/metadata'),
          api.get('/preferences')
        ]);

        if (isMounted) {
          if (metaRes.data) {
            setLanguagesList(metaRes.data.languages || []);
            setCountriesList(metaRes.data.countries || []);
            setGenresList(metaRes.data.genres || []);
          }

          if (prefRes.data) {
            setSelectedLanguages(prefRes.data.languages || []);
            setSelectedCountry(prefRes.data.country || user?.country || 'India');
            setSelectedGenres(prefRes.data.preferredGenres || []);
            setSelectedArtists(prefRes.data.favoriteArtists || []);
            setAge(String(prefRes.data.age || user?.age || '21'));
            if (typeof prefRes.data.personalizationEnabled === 'boolean') {
              setPersonalizationEnabled(prefRes.data.personalizationEnabled);
            }
          }
        }
      } catch (err) {
        console.error('Failed to load preferences:', err);
      } finally {
        if (isMounted) setIsLoading(false);
      }
    }
    loadData();
    return () => {
      isMounted = false;
    };
  }, [user]);

  // Live Artist Search API
  const searchArtistsApi = useCallback(async (q: string, signal: AbortSignal): Promise<DropdownItem[]> => {
    const res = await api.get('/preferences/artists/search', {
      params: { q, limit: 12 },
      signal
    });
    return (res.data || []).map((a: any) => ({
      id: a.id || a.name,
      name: a.name,
      image: a.image,
      subtext: a.source || 'Artist'
    }));
  }, []);

  // Handlers for MultiSelectSearchDropdown
  const handleToggleLanguage = (item: DropdownItem) => {
    if (selectedLanguages.includes(item.id)) {
      if (selectedLanguages.length <= 1) {
        setErrorMessage('Minimum 1 language required.');
        return;
      }
      setErrorMessage(null);
      setSelectedLanguages(selectedLanguages.filter(c => c !== item.id));
    } else {
      if (selectedLanguages.length >= 6) {
        setErrorMessage('Maximum 6 languages allowed. Please deselect a language to choose another.');
        return;
      }
      setErrorMessage(null);
      setSelectedLanguages([...selectedLanguages, item.id]);
    }
  };

  const handleRemoveLanguage = (id: string) => {
    setSelectedLanguages(selectedLanguages.filter(c => c !== id));
  };

  const handleToggleGenre = (item: DropdownItem) => {
    if (selectedGenres.includes(item.id)) {
      setSelectedGenres(selectedGenres.filter(g => g !== item.id));
    } else {
      if (selectedGenres.length < 5) {
        setSelectedGenres([...selectedGenres, item.id]);
      }
    }
  };

  const handleRemoveGenre = (id: string) => {
    setSelectedGenres(selectedGenres.filter(g => g !== id));
  };

  const handleToggleArtist = (item: DropdownItem) => {
    const exists = selectedArtists.some(a => (a.id || a.name).toLowerCase() === item.id.toLowerCase());
    if (exists) {
      setSelectedArtists(selectedArtists.filter(a => (a.id || a.name).toLowerCase() !== item.id.toLowerCase()));
    } else {
      if (selectedArtists.length < 10) {
        setSelectedArtists([
          ...selectedArtists,
          {
            id: item.id,
            name: item.name,
            image: item.image || `https://ui-avatars.com/api/?name=${encodeURIComponent(item.name)}&background=18181b&color=e11d48`,
            source: item.subtext || 'Artist'
          }
        ]);
      }
    }
  };

  const handleRemoveArtist = (id: string) => {
    setSelectedArtists(selectedArtists.filter(a => (a.id || a.name).toLowerCase() !== id.toLowerCase()));
  };

  // Filtered countries
  const filteredCountries = useMemo(() => {
    if (!countrySearch.trim()) return countriesList;
    const q = countrySearch.toLowerCase();
    return countriesList.filter(
      c => c.name.toLowerCase().includes(q) || c.code.toLowerCase().includes(q)
    );
  }, [countriesList, countrySearch]);

  // Save Preferences
  const handleSave = async () => {
    setErrorMessage(null);
    const ageNum = parseInt(age, 10);
    if (isNaN(ageNum) || ageNum < 13 || ageNum > 100) {
      setErrorMessage('Age must be between 13 and 100.');
      return;
    }

    if (selectedLanguages.length < 1 || selectedLanguages.length > 6) {
      setErrorMessage('Please select between 1 and 6 music languages.');
      return;
    }

    if (selectedGenres.length < 4 || selectedGenres.length > 5) {
      setErrorMessage('Please select between 4 and 5 music genres.');
      return;
    }

    if (selectedArtists.length < 3 || selectedArtists.length > 10) {
      setErrorMessage('Please select between 3 and 10 favorite artists.');
      return;
    }

    setIsSaving(true);
    try {
      const payload = {
        languages: selectedLanguages,
        preferredGenres: selectedGenres,
        favoriteArtists: selectedArtists.map(a => ({
          id: a.id,
          name: a.name,
          image: a.image,
          source: a.source || 'profile'
        })),
        country: selectedCountry,
        age: ageNum
      };

      await api.put('/preferences', payload);

      updateUser({
        country: selectedCountry,
        age: ageNum,
        preferences: {
          ...(user?.preferences || {}),
          languages: selectedLanguages,
          preferredGenres: selectedGenres,
          favoriteArtists: selectedArtists
        }
      });

      setSaveSuccess(true);
      notify("Preferences updated successfully", "success");
      setTimeout(() => setSaveSuccess(false), 3000);

      if (user?.id) {
        try {
          localStorage.setItem(`zenify_selected_country_${user.id}`, selectedCountry);
          if (selectedLanguages[0]) localStorage.setItem(`zenify_selected_language_${user.id}`, selectedLanguages[0]);
        } catch {}
      }

      queryClient.invalidateQueries({ queryKey: ['home-made-for-you'] });
      queryClient.invalidateQueries({ queryKey: ['home-featured'] });
      queryClient.invalidateQueries({ queryKey: ['home-top-country'] });
      queryClient.invalidateQueries({ queryKey: ['home-new-releases-lang'] });
      queryClient.invalidateQueries({ queryKey: ['home-trending-now'] });
      queryClient.invalidateQueries({ queryKey: ['home-popular-artists-lang'] });
      queryClient.invalidateQueries({ queryKey: ['home-genre-playlists'] });
      queryClient.invalidateQueries({ queryKey: ['home-recently-played'] });
      window.dispatchEvent(new CustomEvent('zenify:preferences-updated'));
      window.dispatchEvent(new CustomEvent('zenify:country-language-changed', {
        detail: { country: selectedCountry, language: selectedLanguages[0] }
      }));
    } catch (err: any) {
      console.error('Failed to update preferences:', err);
      const errText = err.response?.data?.message || 'Failed to save preferences.';
      setErrorMessage(errText);
      notify(errText, "error");
    } finally {
      setIsSaving(false);
    }
  };

  // Reset Personalization (Privacy)
  const handleResetPersonalization = async () => {
    setIsResetting(true);
    try {
      await api.post('/activity/reset');
      setResetSuccess(true);
      setIsResetDialogOpen(false);
      setTimeout(() => setResetSuccess(false), 4000);
      queryClient.invalidateQueries();
    } catch (err) {
      console.error('Failed to reset personalization:', err);
    } finally {
      setIsResetting(false);
    }
  };

  // Clear Listening History (Privacy)
  const handleClearHistory = async () => {
    setIsClearingHistory(true);
    try {
      await api.delete('/activity/history');
      notify('Listening history cleared', 'success');
      queryClient.invalidateQueries({ queryKey: ['home-feed'] });
    } catch (err: any) {
      notify('Failed to clear listening history', 'error');
    } finally {
      setIsClearingHistory(false);
    }
  };

  // Toggle Personalization (Privacy)
  const handleTogglePersonalization = async () => {
    try {
      const next = !personalizationEnabled;
      await api.put('/activity/personalization', { enabled: next });
      setPersonalizationEnabled(next);
      notify(next ? 'Personalization enabled' : 'Personalization turned off', 'success');
      queryClient.invalidateQueries({ queryKey: ['home-feed'] });
    } catch {
      notify('Failed to toggle personalization', 'error');
    }
  };

  if (isLoading) {
    return (
      <div className="flex flex-col items-center justify-center gap-3 py-16 text-[13px] text-white/45">
        <Loader2 className="h-5 w-5 animate-spin text-white/60" />
        <span>Loading taste profile…</span>
      </div>
    );
  }

  // Prepare Dropdown item structures
  const languageDropdownItems: DropdownItem[] = languagesList.map(l => ({
    id: l.code,
    name: l.name,
    nativeName: l.nativeName
  }));

  const genreDropdownItems: DropdownItem[] = genresList.map(g => ({
    id: g,
    name: g
  }));

  const selectedArtistDropdownItems: DropdownItem[] = selectedArtists.map(a => ({
    id: a.id || a.name,
    name: a.name,
    image: a.image
  }));

  return (
    <div className="space-y-8">
      {/* Personalization controls — clean hairline action row */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/[0.07] pb-5">
        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={handleTogglePersonalization}
            className={cn(
              "inline-flex h-8 cursor-pointer items-center gap-2 rounded-full px-3.5 text-[12.5px] font-medium ring-1 ring-inset transition-colors",
              personalizationEnabled
                ? "bg-[#30d158]/15 text-[#30d158] ring-[#30d158]/25 hover:bg-[#30d158]/20"
                : "bg-white/[0.05] text-white/60 ring-white/[0.09] hover:bg-white/[0.09]"
            )}
          >
            <span className={cn("h-1.5 w-1.5 rounded-full", personalizationEnabled ? "bg-[#30d158]" : "bg-white/35")} />
            <span>Personalization {personalizationEnabled ? "On" : "Off"}</span>
          </button>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={handleClearHistory}
            disabled={isClearingHistory}
            className="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-full bg-white/[0.06] px-3.5 text-[12.5px] font-medium text-white/80 ring-1 ring-inset ring-white/[0.09] transition-colors hover:bg-white/[0.11] hover:text-white disabled:opacity-45"
          >
            {isClearingHistory ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <RotateCcw className="h-3.5 w-3.5 text-white/55" />}
            <span>Clear History</span>
          </button>

          <Dialog open={isResetDialogOpen} onOpenChange={setIsResetDialogOpen}>
            <DialogTrigger asChild>
              <button
                type="button"
                className="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-full bg-white/[0.06] px-3.5 text-[12.5px] font-medium text-white/80 ring-1 ring-inset ring-white/[0.09] transition-colors hover:bg-white/[0.11] hover:text-white"
              >
                <RotateCcw className="h-3.5 w-3.5 text-white/55" />
                <span>Reset Profile</span>
              </button>
            </DialogTrigger>
            <DialogContent className="max-w-sm rounded-2xl border border-white/[0.1] bg-[#1c1c1e] p-6 text-white shadow-2xl">
              <DialogHeader className="items-center space-y-2 text-center">
                <div className="flex h-11 w-11 items-center justify-center rounded-full bg-white/[0.07] text-[#fa233b]">
                  <RotateCcw className="h-5 w-5" strokeWidth={1.85} />
                </div>
                <DialogTitle className="text-[18px] font-semibold tracking-[-0.02em]">
                  Reset Personalization
                </DialogTitle>
                <DialogDescription className="text-[12.5px] leading-relaxed text-white/50">
                  This clears your computed interest profile, mood tags, and listening history while keeping your saved preferences as a baseline.
                </DialogDescription>
              </DialogHeader>

              <div className="mt-4 flex items-center gap-2.5">
                <button
                  type="button"
                  onClick={() => setIsResetDialogOpen(false)}
                  className="h-9 flex-1 cursor-pointer rounded-full bg-white/[0.08] text-[13px] font-medium text-white/85 transition-colors hover:bg-white/[0.14]"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  onClick={handleResetPersonalization}
                  disabled={isResetting}
                  className="flex h-9 flex-1 cursor-pointer items-center justify-center gap-1.5 rounded-full bg-[#ff453a] text-[13px] font-semibold text-white transition-opacity hover:bg-[#ff453a]/90 disabled:opacity-45"
                >
                  {isResetting ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : "Reset"}
                </button>
              </div>
            </DialogContent>
          </Dialog>
        </div>
      </div>

      {resetSuccess && (
        <div className="flex items-center gap-2 rounded-xl border border-[#30d158]/20 bg-[#30d158]/10 px-4 py-3 text-[13px] text-[#30d158]">
          <Check className="h-4 w-4 shrink-0" />
          <span>Personalization history reset. Your feeds are fresh again.</span>
        </div>
      )}

      {/* Open hairline preference sections */}
      <div className="divide-y divide-white/[0.07]">
        {/* Languages */}
        <div className="pb-6">
          <MultiSelectSearchDropdown
            type="language"
            title="Music Languages"
            placeholder="Search languages (e.g. Tamil, English, Hindi)..."
            items={languageDropdownItems}
            selectedIds={selectedLanguages}
            onToggle={handleToggleLanguage}
            onRemove={handleRemoveLanguage}
            minCount={1}
            maxCount={6}
            idPrefix="pref-lang"
          />
        </div>

        {/* Region & Age */}
        <div className="grid grid-cols-1 gap-5 py-6 sm:grid-cols-2">
          <div className="space-y-2">
            <label className="flex items-center gap-1.5 text-[13px] font-medium text-white/75">
              <Globe className="h-3.5 w-3.5 text-white/45" />
              <span>Country / Region</span>
            </label>
            <div className="relative">
              <button
                type="button"
                onClick={() => setIsCountryDropdownOpen(!isCountryDropdownOpen)}
                className="flex h-10 w-full cursor-pointer items-center justify-between rounded-xl border border-white/[0.09] bg-white/[0.04] px-3.5 text-left text-[13.5px] text-white transition-colors hover:border-white/20"
              >
                <span>{selectedCountry}</span>
                <ChevronDown className={cn("h-4 w-4 text-white/40 transition-transform", isCountryDropdownOpen && "rotate-180")} />
              </button>

              {isCountryDropdownOpen && (
                <div className="absolute left-0 right-0 z-50 mt-2 flex max-h-60 flex-col space-y-2 overflow-hidden rounded-xl border border-white/[0.1] bg-[#1c1c1e] p-2 shadow-2xl">
                  <input
                    type="text"
                    value={countrySearch}
                    onChange={e => setCountrySearch(e.target.value)}
                    placeholder="Search country..."
                    className="h-9 w-full rounded-lg border border-white/[0.09] bg-white/[0.05] px-3 text-[12.5px] text-white placeholder:text-white/35 focus:border-white/25 focus:outline-none"
                    autoFocus
                  />
                  <div className="flex-1 space-y-0.5 overflow-y-auto pr-1">
                    {filteredCountries.map(c => (
                      <button
                        key={c.code}
                        type="button"
                        onClick={() => {
                          setSelectedCountry(c.name);
                          setIsCountryDropdownOpen(false);
                          setCountrySearch('');
                        }}
                        className={cn(
                          "flex w-full cursor-pointer items-center justify-between rounded-lg px-3 py-2 text-left text-[12.5px] transition-colors",
                          selectedCountry === c.name ? "bg-white/[0.1] font-medium text-white" : "text-white/70 hover:bg-white/[0.05]"
                        )}
                      >
                        <span>{c.name}</span>
                        <span className="text-[11px] text-white/35">{c.code}</span>
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>
          </div>

          <div className="space-y-2">
            <label className="text-[13px] font-medium text-white/75">Age</label>
            <input
              type="number"
              min="13"
              max="100"
              value={age}
              onChange={e => setAge(e.target.value)}
              className="h-10 w-full rounded-xl border border-white/[0.09] bg-white/[0.04] px-3.5 text-[13.5px] font-medium tabular-nums text-white focus:border-white/25 focus:outline-none"
            />
          </div>
        </div>

        {/* Genres */}
        <div className="py-6">
          <MultiSelectSearchDropdown
            type="genre"
            title="Music Genres"
            placeholder="Search genres (e.g. Pop, Soundtrack, Hip-Hop, Classical)..."
            items={genreDropdownItems}
            selectedIds={selectedGenres}
            onToggle={handleToggleGenre}
            onRemove={handleRemoveGenre}
            minCount={4}
            maxCount={5}
            idPrefix="pref-genre"
          />
        </div>

        {/* Favorite Artists */}
        <div className="py-6">
          <MultiSelectSearchDropdown
            type="artist"
            title="Favorite Artists"
            placeholder="Search and add artists (e.g. A.R. Rahman, Anirudh, BTS)..."
            items={[]}
            selectedIds={selectedArtists.map(a => a.id || a.name)}
            selectedItems={selectedArtistDropdownItems}
            onToggle={handleToggleArtist}
            onRemove={handleRemoveArtist}
            minCount={3}
            maxCount={10}
            onSearch={searchArtistsApi}
            idPrefix="pref-artist"
          />
        </div>

        {/* Save Bar */}
        <div className="space-y-3 pt-6">
          {errorMessage && (
            <div className="flex items-center gap-2 rounded-xl border border-[#ff453a]/25 bg-[#ff453a]/10 px-4 py-2.5 text-[12.5px] text-[#ff6961]">
              <AlertCircle className="h-4 w-4 shrink-0" />
              <span>{errorMessage}</span>
            </div>
          )}

          <div className="flex items-center justify-between gap-4">
            {saveSuccess ? (
              <span className="flex items-center gap-1.5 text-[13px] font-medium text-[#30d158]">
                <Check className="h-4 w-4" />
                Preferences saved
              </span>
            ) : (
              <div />
            )}

            <button
              type="button"
              onClick={handleSave}
              disabled={isSaving}
              className="inline-flex h-9 min-w-[140px] cursor-pointer items-center justify-center gap-2 rounded-full bg-white px-6 text-[13px] font-semibold text-black transition-opacity hover:bg-white/90 disabled:opacity-45"
            >
              {isSaving ? (
                <>
                  <Loader2 className="h-3.5 w-3.5 animate-spin" />
                  <span>Saving…</span>
                </>
              ) : (
                <span>Save Preferences</span>
              )}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
